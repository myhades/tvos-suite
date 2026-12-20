#include <libavcodec/avcodec.h>
#include <libavutil/cpu.h>
#include <string.h>
#include <sys/prctl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <arm_neon.h>
#include <unistd.h>
#include <sys/mman.h>
#include <fcntl.h>
static uint8x8_t third(uint8x8_t a,uint8x8_t b){
 uint16x8_t sum=vaddq_u16(vaddl_u8(a,b),vmovl_u8(a));
 return vmovn_u16(vreinterpretq_u16_s16(vqrdmulhq_n_s16(vreinterpretq_s16_u16(sum),10923)));
}
static void scale(const AVFrame *f,unsigned char *dst){
 if(f->width!=2880||f->height!=1620||f->linesize[0]<2880||f->linesize[0]>=5000)exit(24);
 for(int y=0;y<1620;y+=3){
  uint8_t *p=f->data[0]+y*f->linesize[0],*q=p+f->linesize[0],*r=q+f->linesize[0];
  for(int x=0;x<2880;x+=24){
   uint8x8x3_t a=vld3_u8(p+x),b=vld3_u8(q+x),c=vld3_u8(r+x);
   uint8x8_t l=third(b.val[0],b.val[1]),h=third(b.val[2],b.val[1]);
   uint8x8x2_t t={{third(third(a.val[0],a.val[1]),l),third(third(a.val[2],a.val[1]),h)}};
   uint8x8x2_t u={{third(third(c.val[0],c.val[1]),l),third(third(c.val[2],c.val[1]),h)}};
   vst2_u8(dst,t);vst2_u8(dst+1920,u);dst+=16;
  }
  dst+=1920;
 }
}
static AVPacket *readpkt(void){
 unsigned n;
 if(fread(&n,4,1,stdin)!=1||n>16*1024*1024)exit(21);
 AVPacket *p=av_packet_alloc();
 if(!p||av_new_packet(p,n)<0||fread(p->data,1,n,stdin)!=n)exit(22);
 return p;
}

// Cache only occupied strips of repeated resting poses. Each row is
// independent, so even fully transparent frames need no pixel allocation.
enum { WIDTH=1920, HEIGHT=1080, BYTES=WIDTH*HEIGHT, MAX_HOLD=64 };
struct hold {
    uint16_t left[HEIGHT], span[HEIGHT];
    size_t size;
    unsigned char *pixels;
};

static void save_hold(struct hold *h, const unsigned char *src) {
    size_t bytes = 0;
    for (int y=0; y<HEIGHT; ++y) {
        const unsigned char *row = src+y*WIDTH;
        int left=0, right=WIDTH;
        while (left<right && !vmaxvq_u8(vld1q_u8(row+left))) left+=16;
        while (right>left && !vmaxvq_u8(vld1q_u8(row+right-16))) right-=16;
        h->left[y]=left;
        h->span[y]=right-left;
        bytes+=right-left;
    }
    h->size=bytes;
    h->pixels=malloc(bytes+1);
    if (!h->pixels) exit(32);
    unsigned char *out=h->pixels;
    for (int y=0; y<HEIGHT; ++y) {
        memcpy(out,src+y*WIDTH+h->left[y],h->span[y]);
        out+=h->span[y];
    }
}

static void restore_hold(const struct hold *h, unsigned char *dst) {
    memset(dst,0,BYTES);
    const unsigned char *p=h->pixels;
    for (int y=0; y<HEIGHT; ++y) {
        memcpy(dst+y*WIDTH+h->left[y],p,h->span[y]);
        p+=h->span[y];
    }
}

static unsigned char *next_slot(unsigned char *map, int count) {
    int *state=(int *)map;
    while (count >= __atomic_load_n(state+1,__ATOMIC_ACQUIRE)+24)
        usleep(3000);
    return map+4096+(count%25)*BYTES;
}

// The GPU ring holds one second of full-size masks. Use otherwise idle
// decoder time during repeated poses to get ahead of harder action shots.
// Store only occupied row spans and bound both the bytes and the frame count.
#include <pthread.h>
enum { AHEAD=144, MAX_BYTES=36*1024*1024 };
static struct hold ahead[AHEAD];
static pthread_mutex_t lock=PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed=PTHREAD_COND_INITIALIZER;
static int produced, consumed, done;
static size_t allocated;

static void enqueue(struct hold *h) {
    pthread_mutex_lock(&lock);
    while (produced-consumed>=AHEAD || allocated+h->size>MAX_BYTES)
        pthread_cond_wait(&changed,&lock);
    ahead[produced++ % AHEAD]=*h;
    allocated+=h->size;
    pthread_cond_signal(&changed);
    pthread_mutex_unlock(&lock);
}

static void *publish(void *arg) {
    unsigned char *map=arg;
    int *state=arg;
    for (;;) {
        pthread_mutex_lock(&lock);
        while (!done && consumed==produced) pthread_cond_wait(&changed,&lock);
        if (consumed==produced) {
            pthread_mutex_unlock(&lock);
            return NULL;
        }
        int n=consumed;
        struct hold h=ahead[n%AHEAD];
        pthread_mutex_unlock(&lock);
        restore_hold(&h,next_slot(map,n));
        free(h.pixels);
        __atomic_store_n(state,n+1,__ATOMIC_RELEASE);
        pthread_mutex_lock(&lock);
        ++consumed;
        allocated-=h.size;
        pthread_cond_signal(&changed);
        pthread_mutex_unlock(&lock);
    }
}

// Each group begins with its repeat count, followed by length-prefixed
// Annex B packets and a zero-length drain marker. Zero repeats ends input.
int main(void) {
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    const size_t frame = BYTES;
    int fd = open("frames", O_RDWR);
    if (fd < 0) return 1;
    unsigned char *map = mmap(NULL, 4096+25*frame, PROT_READ|PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (map == MAP_FAILED) return 2;
    pthread_t writer;
    if (pthread_create(&writer,NULL,publish,map)) return 10;
    AVCodecContext *ctx = avcodec_alloc_context3(avcodec_find_decoder(AV_CODEC_ID_HEVC));
    AVFrame *picture = av_frame_alloc();
    if (!ctx || !picture) return 3;
    ctx->thread_count = 3;
    ctx->thread_type = FF_THREAD_FRAME;
    if (avcodec_open2(ctx, NULL, NULL) < 0) return 4;
    unsigned char *dst=malloc(BYTES);
    if (!dst) return 11;
    for (;;) {
        unsigned repeats;
        if (fread(&repeats, sizeof repeats, 1, stdin)!=1) return 7;
        if (!repeats) break;
        struct hold *cache = repeats > 1 ? calloc(MAX_HOLD, sizeof *cache) : NULL;
        if (repeats>1 && !cache) return 8;
        int saved = 0;
        for (;;) {
            AVPacket *pkt = readpkt();
            int end = !pkt->size;
            int ret = avcodec_send_packet(ctx, end ? NULL : pkt);
            av_packet_free(&pkt);
            if (ret < 0) return 5;
            while ((ret = avcodec_receive_frame(ctx, picture)) == 0) {
                scale(picture,dst);
                av_frame_unref(picture);
                struct hold h;
                save_hold(&h,dst);
                if (cache) {
                    if (saved==MAX_HOLD) return 9;
                    cache[saved]=h;
                    cache[saved].pixels=malloc(h.size+1);
                    if (!cache[saved].pixels) return 12;
                    memcpy(cache[saved++].pixels,h.pixels,h.size);
                }
                enqueue(&h);
            }
            if (ret != AVERROR(EAGAIN) && ret != AVERROR_EOF) return 6;
            if (end) break;
        }
        avcodec_flush_buffers(ctx);
        for (unsigned pass=1;pass<repeats;++pass) {
            for (int i=0;i<saved;++i) {
                struct hold h=cache[i];
                h.pixels=malloc(h.size+1);
                if (!h.pixels) return 13;
                memcpy(h.pixels,cache[i].pixels,h.size);
                enqueue(&h);
            }
        }
        for (int i=0;i<saved;++i) free(cache[i].pixels);
        free(cache);
    }
    free(dst);
    pthread_mutex_lock(&lock);
    done=1;
    pthread_cond_signal(&changed);
    pthread_mutex_unlock(&lock);
    pthread_join(writer,NULL);
    av_frame_free(&picture);
    avcodec_free_context(&ctx);
    return 0;
}

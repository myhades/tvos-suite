#include <libavcodec/avcodec.h>
#include <libavutil/cpu.h>
#include <time.h>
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

// One stream of length-prefixed Annex B packets. The client owns the ring
// and advances consumed only after presentation. No pixel files on flash.
int main(void) {
    const size_t frame = 1920*1080;
    int fd = open("frames", O_RDWR);
    if (fd < 0) return 1;
    unsigned char *map = mmap(NULL, 4096+25*frame, PROT_READ|PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (map == MAP_FAILED) return 2;
    int *state = (int *)map;
    AVCodecContext *ctx = avcodec_alloc_context3(avcodec_find_decoder(AV_CODEC_ID_HEVC));
    AVFrame *picture = av_frame_alloc();
    if (!ctx || !picture) return 3;
    ctx->thread_count = 3;
    ctx->thread_type = FF_THREAD_FRAME;
    if (avcodec_open2(ctx, NULL, NULL) < 0) return 4;
    int count = 0;
    for (;;) {
        AVPacket *pkt = readpkt();
        int end = !pkt->size;
        int ret = avcodec_send_packet(ctx, end ? NULL : pkt);
        av_packet_free(&pkt);
        if (ret < 0) return 5;
        while ((ret = avcodec_receive_frame(ctx, picture)) == 0) {
            while (count >= __atomic_load_n(state+1, __ATOMIC_ACQUIRE)+24)
                usleep(3000);
            scale(picture, map + 4096 + (count%25)*frame);
            av_frame_unref(picture);
            ++count;
            __atomic_store_n(state, count, __ATOMIC_RELEASE);
        }
        if (ret != AVERROR(EAGAIN) && ret != AVERROR_EOF) return 6;
        if (end) break;
    }
    av_frame_free(&picture);
    avcodec_free_context(&ctx);
    return 0;
}

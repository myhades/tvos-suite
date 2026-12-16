/* Single-frame spatial reconstruction shared by the LG worker and desktop preview.
 * at(x,y) reads BGRA from the 720p graphics plane. plan contains premultiplied RGBA8 texels. */
#ifndef CENTER_PROBE_H
#define CENTER_PROBE_H
#include <stdint.h>
#ifndef PROBE_TAP
#define PROBE_TAP at
#endif
enum { W=1280, H=720, X=832, MAX_N=168*270 };
static int supported_grid(int cols) { return cols==56 || cols==112 || cols==168; }

/* At 168 columns the output grid covers 4/3 by 4/3 physical taps per
 * cell. Integrate their overlapping areas. The weights repeat every three
 * output cells, and sum to 16 in both the foreground and graphics plane. */
static void footprint(int x,int y,int cols,int sum[3]) {
    if(cols==168) {
        int left=3-x%3,top=3-y%3;
        int px=X+2*(x+x/3)+1,py=2*(y+y/3)+1;
        const uint8_t *a=PROBE_TAP(px,py),*b=PROBE_TAP(px+2,py);
        const uint8_t *c=PROBE_TAP(px,py+2),*d=PROBE_TAP(px+2,py+2);
        for(int ch=0;ch<3;++ch) {
            int i=2-ch;
            sum[ch]=top*(left*a[i]+(4-left)*b[i])+
                    (4-top)*(left*c[i]+(4-left)*d[i]);
        }
        return;
    }
    int step=448/cols;
    sum[0]=sum[1]=sum[2]=0;
    for(int j=1;j<step;j+=2) for(int i=1;i<step;i+=2) {
        const uint8_t *p=PROBE_TAP(X+x*step+i,y*step+j);
        for(int ch=0;ch<3;++ch) sum[ch]+=p[2-ch];
    }
}
static int probe_initial(int cols,uint8_t *out) {
    if(!supported_grid(cols)) return -1;
    int rows=cols*45/28,taps=cols==112 ? 4 : 16;
    int bright=0;
    for(int y=0;y<rows;++y) for(int x=0;x<cols;++x) {
        int k=y*cols+x;
        int sum[3];
        footprint(x,y,cols,sum);
        for(int ch=0;ch<3;++ch) out[k*3+ch]=(sum[ch]+taps/2)/taps;
        bright+=sum[0]+sum[1]+sum[2]>39*taps;
    }
    return bright>=cols*rows/50;
}
static int phase_score(int phase) {
    int matches[8]={0};
    for(int i=0;i<16;++i) {
        int x=961+64*(i%4),y=97+64*(i/4);
        const uint8_t *l=at(x,y),*r=at(x+2,y);
        const uint8_t *belowL=at(x,y+1),*belowR=at(x+2,y+1);
        // The unmarked row estimates the app's own horizontal gradient.
        // Subtract it before voting so moving art cannot erase the sync mark.
        int sum=0;
        for(int ch=0;ch<3;++ch) sum+=(l[ch]-r[ch])-(belowL[ch]-belowR[ch]);
        if((sum>-9 && sum<9) || sum>33 || sum<-33) continue;
        for(int ph=0;ph<8;++ph) {
            int bits=i&ph;
            int negative=(bits^(bits>>1)^(bits>>2)^(i>>3))&1;
            if(negative==(sum<0)) ++matches[ph];
        }
    }
    int runnerUp=0;
    for(int ph=0;ph<8;++ph)
        if(ph!=phase && matches[ph]>runnerUp) runnerUp=matches[ph];
    return matches[phase]>=runnerUp+3 ? matches[phase] : 0;
}
static int clamp8(int v) { return v<0 ? 0 : v>255 ? 255 : v; }
/* Build a confidence-weighted image pyramid from this capture alone. An
 * opaque control contains no observation of the background beneath it. */
typedef struct {
    uint8_t rgb[3];
    uint8_t weight;
} ProbeColor;

enum { LEVELS=10, PYRAMID_SIZE=MAX_N+84*135+42*68+21*34+11*17+6*9+3*5+2*3+1*2+1 };
static ProbeColor pyramid[PYRAMID_SIZE];

static int observe(int x,int y,int cols,int taps,const uint8_t *plan,ProbeColor *point) {
    int pass=255-plan[3];
    point->weight=0;
    /* Below 1/16 transmission a one-code foreground error overwhelms the
     * captured signal. Use the surrounding image inside those regions. */
    if(pass<16) return 0;
    int sum[3], signal=pass*taps;
    footprint(x,y,cols,sum);
    for(int ch=0;ch<3;++ch) {
        int net=sum[ch]-taps*plan[ch];
        if(net < -taps || net > signal+taps) return 0;
        point->rgb[ch]=clamp8((net*255+signal/2)/signal);
    }
    point->weight=clamp8(pass*4);
    return 1;
}

static void reduce_level(const ProbeColor *src,int w,int h,ProbeColor *dst) {
    for(int y=0;y<h;y+=2) for(int x=0;x<w;x+=2,++dst) {
        int weight=0,sum[3]={0},sites=0;
        for(int j=y;j<=y+1 && j<h;++j) for(int i=x;i<=x+1 && i<w;++i) {
            const ProbeColor *p=src+j*w+i;
            weight+=p->weight; ++sites;
            for(int ch=0;ch<3;++ch) sum[ch]+=p->rgb[ch]*p->weight;
        }
        dst->weight=(weight+sites/2)/sites;
        for(int ch=0;ch<3;++ch) dst->rgb[ch]=weight ? (sum[ch]+weight/2)/weight : 0;
    }
}

static void fill_level(ProbeColor *dst,int w,int h,const ProbeColor *src) {
    int sw=(w+1)/2,sh=(h+1)/2;
    for(int y=0;y<h;++y) for(int x=0;x<w;++x,++dst) {
        if(dst->weight==255) continue;
        int i=x/2,j=y/2;
        int u=x%2 ? (i+1<sw ? i+1 : i) : (i>0 ? i-1 : i);
        int v=y%2 ? (j+1<sh ? j+1 : j) : (j>0 ? j-1 : j);
        for(int ch=0;ch<3;++ch) {
            int surrounding=(9*src[j*sw+i].rgb[ch]+3*src[j*sw+u].rgb[ch]+
                             3*src[v*sw+i].rgb[ch]+src[v*sw+u].rgb[ch]+8)/16;
            dst->rgb[ch]=(dst->weight*dst->rgb[ch]+(255-dst->weight)*surrounding+127)/255;
        }
    }
}

static int probe_reconstruct(int cols,const uint8_t *plan,uint8_t *out) {
    if(!supported_grid(cols) || !plan) return -1;
    int rows=cols*45/28,taps=cols==112 ? 4 : 16;

    int valid=0,bright=0;
    for(int y=0;y<rows;++y) for(int x=0;x<cols;++x) {
        int k=y*cols+x;
        if(observe(x,y,cols,taps,plan+4*k,pyramid+k)) {
            ++valid;
            const uint8_t *rgb=pyramid[k].rgb;
            bright+=rgb[0]+rgb[1]+rgb[2]>39;
        }
    }
    // The foreground plan excludes the presentation marks. Reconstruct
    // only the cells touched by those taps from their unmarked neighbours.
    for(int i=0;i<16;++i) {
        int tx=64+32*(i%4),ty=48+32*(i/4);
        int lastX=((tx+2)*cols-1)/224,lastY=((ty+1)*rows-1)/(H/2);
        for(int y=ty*rows/(H/2);y<=lastY;++y)
            for(int x=tx*cols/224;x<=lastX;++x) pyramid[y*cols+x].weight=0;
    }
    if(valid<cols*rows/32) return 0;
    if(bright<valid/50) return 1;

    int widths[LEVELS]={cols},heights[LEVELS]={rows},offset[LEVELS]={0},last=0;
    while(widths[last]>1 || heights[last]>1) {
        int w=widths[last],h=heights[last],next=last+1;
        widths[next]=(w+1)/2; heights[next]=(h+1)/2;
        offset[next]=offset[last]+w*h;
        reduce_level(pyramid+offset[last],w,h,pyramid+offset[next]);
        last=next;
    }
    for(int n=last-1;n>=0;--n)
        fill_level(pyramid+offset[n],widths[n],heights[n],pyramid+offset[n+1]);
    for(int k=0;k<cols*rows;++k) for(int ch=0;ch<3;++ch) out[3*k+ch]=pyramid[k].rgb[ch];
    return 2;
}
#endif

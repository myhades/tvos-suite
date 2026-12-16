/* Sparse samples from a graphics screenshot owned by this process. The surface
 * ABI is documented in webosbrew/tv-native-apis (libhalgal/include/halgal.h). */
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

typedef struct {
    uint32_t offset;
    void *address;
    uint16_t pitch, bpp, width, height, format;
    uint32_t palette[257], property, vendor;
} Surface;
extern int HAL_GAL_Init(void);
extern int HAL_GAL_CreateSurface(uint32_t, uint32_t, uint32_t, Surface *);
extern int HAL_GAL_CaptureFrameBuffer(Surface *);
extern int HAL_GAL_DestroySurface(Surface *);
static Surface surface;
static uint8_t *frame;
static size_t length;
static int fd=-1, allocated, initialized;
static const uint8_t *at(int x,int y) { return frame+(size_t)y*surface.pitch+x*4; }
static inline const uint8_t *local_tap(int x, int y);
#define PROBE_TAP local_tap
#include "probe.h"
/* Each footprint uses the odd pixel centers in the upper-right crop.
 * Stage them once in normal RAM before spatial reconstruction. Phase
 * markers still read the captured surface directly. */
enum { TAP_COLUMNS = (W-X)/2, TAP_ROWS = H/2 };
static uint32_t cached[TAP_ROWS][TAP_COLUMNS];
static inline const uint8_t *local_tap(int x, int y) {
    return (const uint8_t *)&cached[y / 2][(x - X) / 2];
}
static void stage_taps(void) {
    for (int y = 0; y < TAP_ROWS; ++y) {
        const uint32_t *src = (const uint32_t *)at(X, 2*y + 1);
        for (int x = 0; x < TAP_COLUMNS; ++x)
            cached[y][x] = src[2*x + 1];
    }
}
void center_close(void) {
    if (frame) munmap(frame,length);
    if (fd>=0) close(fd);
    if (allocated) HAL_GAL_DestroySurface(&surface);
    frame=NULL; fd=-1; allocated=0;
}
int center_open(void) {
    if (!initialized && HAL_GAL_Init()) return -1;
    initialized=1;
    memset(&surface,0,sizeof(surface));
    if (HAL_GAL_CreateSurface(W,H,0,&surface)) return -1;
    allocated=1;
    if (HAL_GAL_CaptureFrameBuffer(&surface) || surface.width!=W ||
        surface.height!=H || surface.pitch<W*4) goto fail;
    length=(size_t)surface.pitch*H;
    if (surface.property && surface.property<length) goto fail;
    fd=open("/dev/gfx",O_RDWR|O_CLOEXEC);
    if (fd<0) goto fail;
    frame=mmap(NULL,length,PROT_READ,MAP_SHARED,fd,surface.offset);
    if (frame==MAP_FAILED) {frame=NULL; goto fail;}
    return 0;
fail:
    center_close();
    return -1;
}
int center_initial_sample_full(int cols,uint8_t *out) {
    if (!frame || !supported_grid(cols)) return -1;
    stage_taps();
    return probe_initial(cols,out);
}
/* The graphics surface belongs to this worker and remains unchanged until
 * its next HAL capture. Keep the verified frame while the matching plan arrives. */
int center_capture(int phase,int *score) {
    if(phase<0 || phase>7 || !frame || HAL_GAL_CaptureFrameBuffer(&surface)) return -1;
    *score=phase_score(phase);
    return *score>=9;
}
int center_decode_full(int cols,const uint8_t *plan,uint8_t *out) {
    if (!frame || !supported_grid(cols)) return -1;
    stage_taps();
    return probe_reconstruct(cols,plan,out);
}

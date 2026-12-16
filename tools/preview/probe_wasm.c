/* Desktop binding for the TV decoder. Only the right 448 x 720 pixels of the
 * 1280 x 720 graphics plane are addressable by the probe. Rebuild with
 * clang --target=wasm32 -Oz -nostdlib -fno-builtin -Wl,--no-entry -Wl,--strip-all
 *   -Wl,--export-dynamic tools/preview/probe_wasm.c -o tools/preview/probe.wasm
 * (zig cc -target wasm32-freestanding can be used in place of clang). */
#include <stdint.h>
static uint8_t crop[448*720*4];
static const uint8_t *at(int x,int y) { return crop+4*(y*448 + x-832); }
#include "../../native/center-sampler/probe.h"

static uint8_t result[MAX_N*3], metadata[MAX_N*4];
__attribute__((visibility("default"))) uint8_t *plan(void) { return metadata; }
__attribute__((visibility("default"))) uint8_t *input(void) { return crop; }
__attribute__((visibility("default"))) uint8_t *output(void) { return result; }
__attribute__((visibility("default"))) int initial(int cols) { return probe_initial(cols,result); }
__attribute__((visibility("default"))) int sample(int phase,int cols) {
    if(phase<0 || phase>7) return -1;
    return phase_score(phase)<9 ? 0 : probe_reconstruct(cols,metadata,result);
}

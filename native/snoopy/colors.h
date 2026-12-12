#ifndef SNOOPY_COLORS_H
#define SNOOPY_COLORS_H
#include <stdint.h>
#include <libavutil/pixfmt.h>

static uint8_t channel(int value)
{
    value = (value + 128) >> 8;
    return value < 0 ? 0 : value > 255 ? 255 : value;
}

static void store_pixel(uint8_t *pixel, int yy, int red, int green, int blue)
{
    pixel[0] = channel(yy + red);
    pixel[1] = channel(yy + green);
    pixel[2] = channel(yy + blue);
    pixel[3] = 255;
}

static void snoopy_yuv_rgba(const uint8_t *planes[3], const int pitches[3], int chroma_step,
                            int x, int y, int width, int height, int space, int full,
                            uint8_t *output, int stride)
{
    int hd = space == AVCOL_SPC_BT709;
    int cy = full ? 256 : 298;
    int cr = hd ? (full ? 403 : 459) : (full ? 359 : 409);
    int cb = hd ? (full ? 475 : 541) : (full ? 454 : 516);
    int cg_u = hd ? (full ? 48 : 55) : (full ? 88 : 100);
    int cg_v = hd ? (full ? 120 : 136) : (full ? 183 : 208);
    for (int row = 0; row < height; ++row) {
        const uint8_t *luma = planes[0] + (y+row)*pitches[0] + x;
        const uint8_t *u = planes[1] + ((y+row)/2)*pitches[1] + (x/2)*chroma_step;
        const uint8_t *v = planes[2] + ((y+row)/2)*pitches[2] + (x/2)*chroma_step;
        uint8_t *dst = output + row*stride;
        int level = full ? 0 : 16;
        for (int col = 0; col < width; col += 2) {
            int uu = u[(col/2)*chroma_step] - 128, vv = v[(col/2)*chroma_step] - 128;
            int red = cr*vv, green = -cg_u*uu-cg_v*vv, blue = cb*uu;
            store_pixel(dst+col*4, cy*(luma[col]-level), red, green, blue);
            if (col+1 < width) store_pixel(dst+(col+1)*4, cy*(luma[col+1]-level), red, green, blue);
        }
    }
}

#endif

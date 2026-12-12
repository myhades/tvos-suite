/* Off-screen HEVC decode using the stateful V4L2 memory-to-memory API. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <linux/videodev2.h>
#include "colors.h"

#define INPUT V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE
#define OUTPUT V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE
#define INPUT_BYTES (2*1024*1024)
#define BUFFER_LIMIT 16

typedef struct {
    void *data[2];
    size_t size[2];
    bool busy;
} Buffer;

typedef struct {
    enum v4l2_buf_type type;
    unsigned count, planes;
    Buffer buffers[BUFFER_LIMIT];
    bool streaming;
} Queue;

typedef struct {
    int fd, held;
    Queue input, output;
    unsigned width, height, strides[2], uv_offset;
    const uint8_t *y, *uv;
    uint8_t *pixels;
    size_t pixel_capacity;
} Hardware;

static int control(int fd, unsigned long request, void *data)
{
    int status;
    do { status = ioctl(fd, request, data); } while (status < 0 && errno == EINTR);
    return status < 0 ? -errno : status;
}

static void release_queue(int fd, Queue *queue)
{
    if (queue->streaming) control(fd, VIDIOC_STREAMOFF, &queue->type);
    for (unsigned i = 0; i < queue->count; ++i) {
        for (unsigned n = 0; n < queue->planes; ++n) {
            Buffer *buffer = &queue->buffers[i];
            if (buffer->data[n] != MAP_FAILED && buffer->data[n])
                munmap(buffer->data[n], buffer->size[n]);
        }
    }
}

void snoopy_hw_close(Hardware *decoder)
{
    if (!decoder) return;
    release_queue(decoder->fd, &decoder->output);
    release_queue(decoder->fd, &decoder->input);
    if (decoder->fd >= 0) close(decoder->fd);
    free(decoder->pixels);
    free(decoder);
}

static struct v4l2_buffer request(const Queue *queue, struct v4l2_plane *planes, unsigned index)
{
    return (struct v4l2_buffer){.index=index, .type=queue->type, .memory=V4L2_MEMORY_MMAP,
                                .length=queue->planes, .m.planes=planes};
}

static int allocate(int fd, Queue *queue, unsigned count, unsigned planes)
{
    struct v4l2_requestbuffers pool = {.count=count, .type=queue->type, .memory=V4L2_MEMORY_MMAP};
    int status = control(fd, VIDIOC_REQBUFS, &pool);
    if (status < 0) return status;
    if (!pool.count || pool.count > BUFFER_LIMIT || !planes || planes > 2) return -EINVAL;
    queue->count = pool.count;
    queue->planes = planes;
    for (unsigned i = 0; i < queue->count; ++i) {
        struct v4l2_plane map[2] = {0};
        struct v4l2_buffer query = request(queue, map, i);
        status = control(fd, VIDIOC_QUERYBUF, &query);
        if (status < 0) return status;
        for (unsigned n = 0; n < planes; ++n) {
            Buffer *buffer = &queue->buffers[i];
            buffer->size[n] = map[n].length;
            buffer->data[n] = mmap(NULL, map[n].length, PROT_READ|PROT_WRITE, MAP_SHARED,
                                    fd, map[n].m.mem_offset);
            if (buffer->data[n] == MAP_FAILED) return -errno;
        }
    }
    return 0;
}

static int queue_buffer(int fd, Queue *queue, unsigned index, unsigned bytes, int64_t pts)
{
    struct v4l2_plane planes[2] = {0};
    struct v4l2_buffer buffer = request(queue, planes, index);
    for (unsigned n = 0; n < queue->planes; ++n) planes[n].length = queue->buffers[index].size[n];
    planes[0].bytesused = bytes;
    if (queue->type == INPUT) {
        buffer.timestamp.tv_sec = pts / 1000000;
        buffer.timestamp.tv_usec = pts % 1000000;
        buffer.flags = V4L2_BUF_FLAG_TIMESTAMP_COPY;
        buffer.field = V4L2_FIELD_NONE;
    }
    return control(fd, VIDIOC_QBUF, &buffer);
}

static bool capture_size(int fd, unsigned width, unsigned height, uint32_t fourcc)
{
    struct v4l2_frmsizeenum entry = {.pixel_format=fourcc};
    while (control(fd, VIDIOC_ENUM_FRAMESIZES, &entry) >= 0) {
        if (entry.type == V4L2_FRMSIZE_TYPE_DISCRETE) {
            if (entry.discrete.width == width && entry.discrete.height == height) return true;
        } else if (width >= entry.stepwise.min_width && width <= entry.stepwise.max_width &&
                   height >= entry.stepwise.min_height && height <= entry.stepwise.max_height) {
            return true;
        }
        ++entry.index;
    }
    return false;
}

Hardware *snoopy_hw_open(const char *path, unsigned width, unsigned height, int *status)
{
    *status = -EINVAL;
    if (!width || !height || width > 4096 || height > 2160 || (width | height) & 1) return NULL;
    Hardware *decoder = calloc(1, sizeof(*decoder));
    if (!decoder) { *status = -ENOMEM; return NULL; }
    decoder->fd = open(path, O_RDWR|O_NONBLOCK|O_CLOEXEC);
    if (decoder->fd == -1) { *status = -errno; goto fail; }
    decoder->held = -1;
    decoder->input.type = INPUT;
    decoder->output.type = OUTPUT;
    struct v4l2_format input = {.type=INPUT, .fmt.pix_mp={
        .width=width, .height=height, .pixelformat=V4L2_PIX_FMT_HEVC, .field=V4L2_FIELD_NONE,
        .num_planes=1, .plane_fmt={{.sizeimage=INPUT_BYTES}}}};
    *status = control(decoder->fd, VIDIOC_S_FMT, &input);
    if (*status < 0) goto fail;
    if (input.fmt.pix_mp.pixelformat != V4L2_PIX_FMT_HEVC) { *status = -ENOTSUP; goto fail; }
    // This LG driver can decode larger frames for its display plane. Its raw
    // capture formats advertise a separate, lower limit.
    if ((width > 1920 || height > 1920) && !capture_size(decoder->fd, width, height, V4L2_PIX_FMT_NV12M) &&
        !capture_size(decoder->fd, width, height, V4L2_PIX_FMT_NV12)) {
        *status = -ENOTSUP;
        goto fail;
    }

    decoder->width = width;
    decoder->height = height;
    struct v4l2_event_subscription subscription = {.type=V4L2_EVENT_SOURCE_CHANGE};
    *status = control(decoder->fd, VIDIOC_SUBSCRIBE_EVENT, &subscription);
    if (*status < 0) goto fail;
    *status = allocate(decoder->fd, &decoder->input, 4, 1);
    if (*status < 0) goto fail;
    *status = control(decoder->fd, VIDIOC_STREAMON, &decoder->input.type);
    if (*status < 0) goto fail;
    decoder->input.streaming = true;
    return decoder;
fail:
    snoopy_hw_close(decoder);
    return NULL;
}

int snoopy_hw_send(Hardware *decoder, const uint8_t *data, size_t length, int64_t pts)
{
    Queue *input = &decoder->input;
    unsigned index;
    for (index = 0; index < input->count; ++index) {
        if (!input->buffers[index].busy) break;
    }
    if (index == input->count) {
        struct v4l2_plane planes[2] = {0};
        struct v4l2_buffer buffer = request(input, planes, 0);
        int status = control(decoder->fd, VIDIOC_DQBUF, &buffer);
        if (status == -EAGAIN) return 0;
        if (status < 0) return status;
        index = buffer.index;
        if (index >= input->count) return -EIO;
        input->buffers[index].busy = false;
    }
    Buffer *slot = &input->buffers[index];
    if (length > slot->size[0]) return -EOVERFLOW;
    memcpy(slot->data[0], data, length);
    int status = queue_buffer(decoder->fd, input, index, length, pts);
    if (status < 0) return status;
    slot->busy = true;
    return 1;
}

int snoopy_hw_end(Hardware *decoder)
{
    struct v4l2_decoder_cmd command = {.cmd=V4L2_DEC_CMD_STOP};
    return control(decoder->fd, VIDIOC_DECODER_CMD, &command);
}

static int start_capture(Hardware *decoder)
{
    struct v4l2_event event;
    int status = control(decoder->fd, VIDIOC_DQEVENT, &event);
    if (status < 0 && status != -EAGAIN && status != -ENOENT) return status;

    struct v4l2_format output = {.type=OUTPUT};
    status = control(decoder->fd, VIDIOC_G_FMT, &output);
    if (status == -EAGAIN || status == -EINVAL || status == -ENOENT) return 0;
    if (status < 0) return status;
    struct v4l2_pix_format_mplane *format = &output.fmt.pix_mp;
    if (format->width < decoder->width || format->height < decoder->height) return 0;
    format->pixelformat = V4L2_PIX_FMT_NV12M;
    status = control(decoder->fd, VIDIOC_S_FMT, &output);
    if (status < 0) {
        format->pixelformat = V4L2_PIX_FMT_NV12;
        status = control(decoder->fd, VIDIOC_S_FMT, &output);
    }
    if (status == -EAGAIN || status == -EINVAL || status == -ENOENT) return 0;
    if (status < 0) return status;
    if (format->width < decoder->width || format->height < decoder->height) return -ENOTSUP;
    decoder->strides[0] = format->plane_fmt[0].bytesperline;
    if (format->pixelformat == V4L2_PIX_FMT_NV12M && format->num_planes == 2) {
        decoder->strides[1] = format->plane_fmt[1].bytesperline;
    } else if (format->pixelformat == V4L2_PIX_FMT_NV12 && format->num_planes == 1) {
        decoder->strides[1] = decoder->strides[0];
        // The driver's plane allocation includes padding below the visible rows.
        decoder->uv_offset = format->plane_fmt[0].sizeimage / 3 * 2;
    } else {
        return -ENOTSUP;
    }
    struct v4l2_control minimum = {.id=V4L2_CID_MIN_BUFFERS_FOR_CAPTURE};
    unsigned count = 6;
    if (control(decoder->fd, VIDIOC_G_CTRL, &minimum) >= 0 && minimum.value >= 0 &&
        (unsigned)minimum.value > count) count = minimum.value;
    if (count > BUFFER_LIMIT) return -ENOTSUP;
    status = allocate(decoder->fd, &decoder->output, count, format->num_planes);
    if (status < 0) return status;
    for (unsigned i = 0; i < decoder->output.count; ++i) {
        status = queue_buffer(decoder->fd, &decoder->output, i, 0, 0);
        if (status < 0) return status;
    }
    status = control(decoder->fd, VIDIOC_STREAMON, &decoder->output.type);
    if (status < 0) return status;
    decoder->output.streaming = true;
    return 1;
}

int snoopy_hw_streaming(const Hardware *decoder)
{
    return decoder->output.streaming;
}

int snoopy_hw_receive(Hardware *decoder, int64_t *pts, unsigned *last)
{
    Queue *output = &decoder->output;
    if (!output->streaming) {
        int status = start_capture(decoder);
        if (status <= 0) return status;
    }
    if (decoder->held >= 0) {
        int status = queue_buffer(decoder->fd, output, decoder->held, 0, 0);
        decoder->held = -1;
        if (status < 0) return status;
    }
    struct v4l2_plane planes[2] = {0};
    struct v4l2_buffer buffer = request(output, planes, 0);
    int status = control(decoder->fd, VIDIOC_DQBUF, &buffer);
    if (status == -EAGAIN) return 0;
    if (status < 0) return status;
    if (buffer.index >= output->count || buffer.flags & V4L2_BUF_FLAG_ERROR) return -EIO;
    decoder->held = buffer.index;
    *last = !!(buffer.flags & V4L2_BUF_FLAG_LAST);
    *pts = (int64_t)buffer.timestamp.tv_sec*1000000+buffer.timestamp.tv_usec;
    if (!planes[0].bytesused) return 0;
    Buffer *slot = &output->buffers[buffer.index];
    size_t y_end = (size_t)decoder->height*decoder->strides[0];
    size_t uv_end = (size_t)(decoder->height/2)*decoder->strides[1];
    if (decoder->strides[0] < decoder->width || decoder->strides[1] < decoder->width ||
        planes[0].data_offset+y_end > slot->size[0]) return -EIO;
    decoder->y = (const uint8_t *)slot->data[0]+planes[0].data_offset;
    if (output->planes == 2) {
        if (planes[1].data_offset+uv_end > slot->size[1]) return -EIO;
        decoder->uv = (const uint8_t *)slot->data[1]+planes[1].data_offset;
    } else {
        if (decoder->uv_offset < y_end || planes[0].data_offset+decoder->uv_offset+uv_end > slot->size[0])
            return -EIO;
        decoder->uv = decoder->y+decoder->uv_offset;
    }
    return 1;
}

const uint8_t *snoopy_hw_luma(const Hardware *decoder, unsigned *stride)
{
    *stride = decoder->strides[0];
    return decoder->y;
}

typedef struct {
    unsigned offset, next, fraction;
} Sample;

static Sample sample(unsigned index, unsigned source, unsigned target)
{
    int coordinate = (int)(((2*index+1)*source*128u)/target)-128;
    if (coordinate < 0) coordinate = 0;
    unsigned offset = (unsigned)coordinate >> 8;
    return (Sample){offset, offset+1 < source ? offset+1 : offset, (unsigned)coordinate & 255};
}

/* Pixel-center bilinear scaling for one channel, including interleaved UV. */
static void scale_plane(const uint8_t *source, unsigned w, unsigned h, unsigned pitch, unsigned step,
                        uint8_t *target, unsigned width, unsigned height, unsigned stride, unsigned spacing)
{
    Sample xs[4096];
    for (unsigned col = 0; col < width; ++col) {
        xs[col] = sample(col, w, width);
        xs[col].offset *= step;
        xs[col].next *= step;
    }
    for (unsigned row = 0; row < height; ++row) {
        Sample y = sample(row, h, height);
        const uint8_t *top = source+y.offset*pitch;
        const uint8_t *bottom = source+y.next*pitch;
        uint8_t *out = target+row*stride;
        for (unsigned col = 0; col < width; ++col) {
            Sample x = xs[col];
            unsigned a = top[x.offset]*(256-x.fraction)+top[x.next]*x.fraction;
            unsigned b = bottom[x.offset]*(256-x.fraction)+bottom[x.next]*x.fraction;
            *out = (uint8_t)((a*(256-y.fraction)+b*y.fraction+32768)>>16);
            out += spacing;
        }
    }
}

int snoopy_hw_scale_luma(const uint8_t *source, unsigned w, unsigned h, unsigned pitch,
                         uint8_t *target, unsigned width, unsigned height)
{
    if (!w || !h || !width || !height || width > 4096 || w > 4096 ||
        height > 2160 || h > 2160 || pitch < w) return -EINVAL;
    scale_plane(source, w, h, pitch, 1, target, width, height, width, 1);
    return 0;
}

int snoopy_hw_rgba(Hardware *decoder, unsigned x, unsigned y, unsigned w, unsigned h,
                   unsigned width, unsigned height, int colorspace, int full, uint8_t *data, int stride)
{
    if ((x | y | w | h) & 1 || x+w > decoder->width || y+h > decoder->height ||
        !width || width > 4096 || !height || height > 2160) return -EINVAL;
    size_t y_size = (size_t)w*h;
    size_t capacity = y_size+y_size/2;
    bool resize = w != width || h != height;
    unsigned cw = (width+1)/2, ch = (height+1)/2, cp = cw*2;
    size_t scaled_y = (size_t)width*height;
    size_t scaled_offset = capacity;
    if (resize) capacity += scaled_y+(size_t)cp*ch;
    if (capacity > decoder->pixel_capacity) {
        uint8_t *grown = realloc(decoder->pixels, capacity);
        if (!grown) return -ENOMEM;
        decoder->pixels = grown;
        decoder->pixel_capacity = capacity;
    }
    // DMA mappings are slow to revisit. Copy each cropped row only once.
    uint8_t *uv = decoder->pixels+y_size;
    for (unsigned row = 0; row < h; ++row)
        memcpy(decoder->pixels+row*w, decoder->y+(y+row)*decoder->strides[0]+x, w);
    for (unsigned row = 0; row < h/2; ++row)
        memcpy(uv+row*w, decoder->uv+(y/2+row)*decoder->strides[1]+x, w);
    uint8_t *luma = decoder->pixels;
    if (resize) {
        luma = decoder->pixels+scaled_offset;
        uint8_t *chroma = luma+scaled_y;
        scale_plane(decoder->pixels, w, h, w, 1, luma, width, height, width, 1);
        scale_plane(uv, w/2, h/2, w, 2, chroma, cw, ch, cp, 2);
        scale_plane(uv+1, w/2, h/2, w, 2, chroma+1, cw, ch, cp, 2);
        uv = chroma;
    }
    const uint8_t *source[3] = {luma, uv, uv+1};
    int strides[3] = {width, resize ? cp : w, resize ? cp : w};
    snoopy_yuv_rgba(source, strides, 2, 0, 0, width, height, colorspace, full, data, stride);
    return height;
}

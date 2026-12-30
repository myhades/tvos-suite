/* Small ABI adapter for the FFmpeg libraries provided by webOS TV 25 and 26. */
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libavutil/mem.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>
#include "colors.h"

typedef struct {
    AVFormatContext *format;
    AVPacket *packet;
    AVStream *stream;
} Media;

typedef struct {
    AVCodecContext *codec;
    AVFrame *frame;
    struct SwsContext *scale;
    SwrContext *resample;
    AVPacket *aux;
} Decoder;

void snoopy_close_media(Media *media)
{
    if (!media) return;
    av_packet_free(&media->packet);
    avformat_close_input(&media->format);
    free(media);
}

Media *snoopy_open_media(const char *path, int audio)
{
    Media *media = calloc(1, sizeof(*media));
    if (!media) return NULL;
    if (avformat_open_input(&media->format, path, NULL, NULL) >= 0) {
        enum AVMediaType type = audio ? AVMEDIA_TYPE_AUDIO : AVMEDIA_TYPE_VIDEO;
        for (unsigned i = 0; i < media->format->nb_streams; ++i) {
            AVStream *stream = media->format->streams[i];
            if (stream->codecpar->codec_type == type) {
                media->stream = stream;
                media->packet = av_packet_alloc();
                if (media->packet) return media;
                break;
            }
        }
    }
    snoopy_close_media(media);
    return NULL;
}

int64_t snoopy_frame_count(const Media *media)
{
    return media->stream->nb_frames;
}

double snoopy_frame_rate(const Media *media)
{
    return av_q2d(media->stream->avg_frame_rate);
}

int snoopy_video_info(const Media *media, int *width, int *height, int *colorspace, int *full)
{
    const AVCodecParameters *codec = media->stream->codecpar;
    *width = codec->width;
    *height = codec->height;
    *colorspace = codec->color_space;
    *full = codec->color_range == AVCOL_RANGE_JPEG;
    return codec->codec_id == AV_CODEC_ID_HEVC;
}

int64_t snoopy_packet_pts(const Media *media)
{
    int64_t pts = media->packet->pts;
    return pts == AV_NOPTS_VALUE ? INT64_MIN : av_rescale_q(pts, media->stream->time_base, AV_TIME_BASE_Q);
}

int snoopy_config(const Media *media, const uint8_t **out)
{
    *out = media->stream->codecpar->extradata;
    return media->stream->codecpar->extradata_size;
}

int snoopy_read(Media *media, const uint8_t **out)
{
    av_packet_unref(media->packet);
    int status;
    while ((status = av_read_frame(media->format, media->packet)) >= 0) {
        if (media->packet->stream_index == media->stream->index && media->packet->size) {
            *out = media->packet->data;
            return media->packet->size;
        }
        av_packet_unref(media->packet);
    }
    return status == AVERROR_EOF ? 0 : status;
}

void snoopy_close_decoder(Decoder *decoder)
{
    if (!decoder) return;
    av_frame_free(&decoder->frame);
    av_packet_free(&decoder->aux);
    avcodec_free_context(&decoder->codec);
    sws_freeContext(decoder->scale);
    swr_free(&decoder->resample);
    free(decoder);
}

Decoder *snoopy_open_decoder(const Media *media, const uint8_t *headers, int size)
{
    const AVCodecParameters *parameters = media->stream->codecpar;
    const AVCodec *codec = avcodec_find_decoder(parameters->codec_id);
    if (!codec) return NULL;
    Decoder *decoder = calloc(1, sizeof(*decoder));
    if (!decoder) return NULL;

    decoder->codec = avcodec_alloc_context3(codec);
    decoder->frame = av_frame_alloc();
    decoder->aux = av_packet_alloc();
    if (!decoder->codec || !decoder->frame || !decoder->aux) goto fail;
    if (headers) {
        decoder->codec->extradata = av_mallocz(size + AV_INPUT_BUFFER_PADDING_SIZE);
        if (!decoder->codec->extradata) goto fail;
        memcpy(decoder->codec->extradata, headers, size);
        decoder->codec->extradata_size = size;
    } else if (avcodec_parameters_to_context(decoder->codec, parameters) < 0) {
        goto fail;
    }
    if (parameters->codec_type == AVMEDIA_TYPE_VIDEO) {
        decoder->codec->thread_count = headers ? 2 : 4;
        decoder->codec->thread_type = headers ? FF_THREAD_SLICE : FF_THREAD_FRAME;
    }
    if (avcodec_open2(decoder->codec, codec, NULL) >= 0) return decoder;
fail:
    snoopy_close_decoder(decoder);
    return NULL;
}

/* A non-null media sends its original sample, preserving timestamps and AAC
   priming info. Alpha samples use an independent decoder and Annex B data. */
int snoopy_send(Decoder *decoder, const Media *media, const uint8_t *data, int size)
{
    if (media) return avcodec_send_packet(decoder->codec, media->packet);
    if (!data) return avcodec_send_packet(decoder->codec, NULL);
    int status = av_new_packet(decoder->aux, size);
    if (status < 0) return status;
    memcpy(decoder->aux->data, data, size);
    status = avcodec_send_packet(decoder->codec, decoder->aux);
    av_packet_unref(decoder->aux);
    return status;
}

int snoopy_receive(Decoder *decoder)
{
    int status = avcodec_receive_frame(decoder->codec, decoder->frame);
    return status == AVERROR(EAGAIN) || status == AVERROR_EOF ? 0 : status < 0 ? status : 1;
}

AVFrame *snoopy_hold(const Decoder *decoder)
{
    return av_frame_clone(decoder->frame);
}

void snoopy_release(AVFrame *frame)
{
    av_frame_free(&frame);
}

const uint8_t *snoopy_luma(const AVFrame *frame, int *width, int *height, int *stride)
{
    *width = frame->width;
    *height = frame->height;
    *stride = frame->linesize[0];
    return frame->data[0];
}

int snoopy_convert(Decoder *decoder, const AVFrame *held, int x, int y, int w, int h,
                   int width, int height, int gray, uint8_t *output, int stride)
{
    const AVFrame *frame = held ? held : decoder->frame;
    const uint8_t *planes[4] = {frame->data[0], frame->data[1], frame->data[2], frame->data[3]};
    if (w && h && !gray) {
        if (x < 0 || y < 0 || w > frame->width-x || h > frame->height-y ||
            w != width || h != height || (x & 1) ||
            (frame->format != AV_PIX_FMT_YUV420P && frame->format != AV_PIX_FMT_YUVJ420P &&
             frame->format != AV_PIX_FMT_YUVA420P))
            return AVERROR(EINVAL);
        snoopy_yuv_rgba(planes, frame->linesize, 1, x, y, w, h, frame->colorspace,
                        frame->color_range == AVCOL_RANGE_JPEG || frame->format == AV_PIX_FMT_YUVJ420P,
                        output, stride);
        return h;
    }
    enum AVPixelFormat source = frame->format;
    int full = frame->color_range == AVCOL_RANGE_JPEG;
    if (source == AV_PIX_FMT_YUVJ420P) {
        source = AV_PIX_FMT_YUV420P;
        full = 1;
    }
    enum AVPixelFormat format = gray ? AV_PIX_FMT_GRAY8 : AV_PIX_FMT_RGBA;
    decoder->scale = sws_getCachedContext(decoder->scale, frame->width, frame->height, source,
                                          width, height, format, SWS_BILINEAR, NULL, NULL, NULL);
    if (!decoder->scale) return AVERROR(ENOMEM);
    const int *table = sws_getCoefficients(frame->colorspace);
    sws_setColorspaceDetails(decoder->scale, table, full,
                             table, 1, 0, 1 << 16, 1 << 16);
    uint8_t *target[4] = {output, NULL, NULL, NULL};
    int strides[4] = {stride, 0, 0, 0};
    return sws_scale(decoder->scale, planes, frame->linesize, 0, frame->height, target, strides);
}

int snoopy_audio_capacity(Decoder *decoder, int rate, int flush)
{
    AVFrame *frame = decoder->frame;
    if (flush && !decoder->resample) return 0;
    if (!decoder->resample) {
#if LIBAVCODEC_VERSION_MAJOR == 59
        // webOS 25 ships FFmpeg 5.0, before AVChannelLayout was introduced.
        int64_t layout = frame->channel_layout;
        if (!layout) layout = av_get_default_channel_layout(frame->channels);
        if (!layout) return AVERROR(EINVAL);
        decoder->resample = swr_alloc_set_opts(NULL, AV_CH_LAYOUT_STEREO, AV_SAMPLE_FMT_S16,
                                              rate, layout, frame->format, frame->sample_rate, 0, NULL);
        if (!decoder->resample) return AVERROR(ENOMEM);
        int status;
#elif LIBAVCODEC_VERSION_MAJOR == 60
        AVChannelLayout stereo = AV_CHANNEL_LAYOUT_STEREO;
        int status = swr_alloc_set_opts2(&decoder->resample, &stereo, AV_SAMPLE_FMT_S16, rate,
                                         &frame->ch_layout, frame->format, frame->sample_rate, 0, NULL);
        if (status < 0) return status;
#else
#error Unsupported firmware FFmpeg ABI
#endif
        status = swr_init(decoder->resample);
        if (status < 0) return status;
    }
    return swr_get_out_samples(decoder->resample, flush ? 0 : frame->nb_samples);
}

int snoopy_audio(Decoder *decoder, int flush, int capacity, uint8_t *output)
{
    AVFrame *frame = decoder->frame;
    return swr_convert(decoder->resample, &output, capacity,
                       flush ? NULL : (const uint8_t **)frame->extended_data,
                       flush ? 0 : frame->nb_samples);
}


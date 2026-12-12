#!/bin/sh
# Run with a configured FFmpeg 6.1 source tree. Only its headers are needed.
set -eu
headers=${1:?Usage: build.sh /path/to/configured-ffmpeg-6.1}
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
target="$here/../../app/screensaver/snoopy/libsnoopymedia.so"
"${CC:-arm-linux-gnueabi-gcc}" -std=c11 -O3 -mcpu=cortex-a9 -mfpu=neon -mfloat-abi=softfp \
    -Wall -Wextra -Werror -fPIC -shared \
    -I "$headers" "$here/media.c" "$here/v4l2.c" -o "$target"
"${STRIP:-arm-linux-gnueabi-strip}" --strip-unneeded "$target"

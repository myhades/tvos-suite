#!/bin/sh
# Run once per configured firmware header tree (5.0.1 and 6.1.1).
set -eu
headers=${1:?Usage: build.sh /path/to/configured-ffmpeg-5-or-6}
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
major=$(awk '/^#define LIBAVCODEC_VERSION_MAJOR[[:space:]]/ {print $3}' "$headers"/libavcodec/version*.h | head -1)
case "$major" in
    59) suffix=5 ;;
    60) suffix= ;;
    *) echo "Unsupported libavcodec major: $major" >&2; exit 1 ;;
esac
target="$here/../../app/screensaver/snoopy/libsnoopymedia$suffix.so"
"${CC:-arm-linux-gnueabi-gcc}" -std=c11 -O3 -mcpu=cortex-a9 -mfpu=neon -mfloat-abi=softfp \
    -Wall -Wextra -Werror -fPIC -shared \
    -I "$headers" "$here/media.c" "$here/v4l2.c" -o "$target"
"${STRIP:-arm-linux-gnueabi-strip}" --strip-unneeded "$target"

#!/bin/sh
# Build the auxiliary HEVC reader and webOS Qt 5.12 scene graph module.
# FFMPEG_SRC is an unpacked FFmpeg 6.1.1 source tree.
# QT_SYSROOT contains Qt 5.12 ARM headers and GLES2 headers.
set -eu
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
out="$src/../../app/screensaver/snoopy"
: "${FFMPEG_SRC:?}" "${QT_SYSROOT:?}" "${ARM64_SYSROOT:?}"
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cd "$build"
"$FFMPEG_SRC/configure" --disable-all --disable-autodetect --enable-avcodec \
    --enable-avutil --enable-decoder=hevc --enable-pthreads --enable-cross-compile \
    --arch=aarch64 --sysroot="$ARM64_SYSROOT" --target-os=linux \
    --cross-prefix=aarch64-linux-gnu- --cpu=cortex-a76 \
    --extra-cflags='-ffunction-sections -fdata-sections' --disable-debug --disable-doc --disable-programs
make -j"${JOBS:-4}" libavcodec/libavcodec.a libavutil/libavutil.a
aarch64-linux-gnu-gcc --sysroot="$ARM64_SYSROOT" -O3 -mcpu=cortex-a76 -I. -I"$FFMPEG_SRC" \
    "$src/alpha.c" libavcodec/libavcodec.a libavutil/libavutil.a -static -s -lm -pthread -latomic -o "$out/alpha64"

cp "$src/matte.cpp" .
q="$QT_SYSROOT/usr/include/arm-linux-gnueabihf/qt5"
set -- "-I$q" "-I$q/QtCore" "-I$q/QtGui" "-I$q/QtQuick" "-I$q/QtQml" "-I$QT_SYSROOT/usr/include"
"${MOC:-moc}" "$@" matte.cpp -o matte.moc
# A Qt 5.15 host moc emits a helper not yet present in 5.12 headers.
sed -i -E 's/QMetaObject::SuperData::link<([^>]+)>\(\)/\&\1/' matte.moc
arm-linux-gnueabi-g++ -std=c++14 -ffunction-sections -fdata-sections -fPIC -O3 \
    -mcpu=cortex-a76 -mfpu=neon -mfloat-abi=softfp -Wl,--gc-sections -shared "$@" \
    matte.cpp -o "$out/Yard/libmatte.so" -s

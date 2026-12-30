#!/bin/bash
# Linux x86_64 builder. No target code is executed during cross packaging.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
out=$(realpath -m "${1:-$repo/dist/airplay.zip}")
mkdir -p "$(dirname "$out")"
mkdir -p "$repo/.preview/tmp"
work=$(mktemp -d "$repo/.preview/tmp/airplay-XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
uv python install cpython-3.12.12-linux-aarch64-gnu --no-bin -i "$work/uvpy"
src=$work/uvpy/cpython-3.12.12-linux-aarch64-gnu
test "$(cat "$src/BUILD")" = 20260211
mkdir -p python/{bin,lib,licenses}
cp "$src/bin/python3.12" python/bin/
cp "$src/lib/libpython3.12.so.1.0" "$src/lib/libpython3.so" python/lib/
cp -a "$src/lib/python3.12" python/lib/
site=python/lib/python3.12/site-packages
rm -rf "$site" python/lib/python3.12/{ensurepip,idlelib,turtledemo,tkinter}
uv pip install --target "$site" --require-hashes --no-deps --only-binary=:all: \
    --python-version 3.12 --python-platform aarch64-manylinux_2_28 -r "$repo/components/airplay/requirements.lock"
if [ -n "${SUITE_GCC_SYSROOT:-}" ]; then
    sys=$SUITE_GCC_SYSROOT
else
    apt download libgcc-s1-arm64-cross gcc-14-cross-base
    sys=$work/sys
    for f in ./*.deb; do dpkg-deb -x "$f" "$sys"; done
fi
cp "$sys/usr/aarch64-linux-gnu/lib/libgcc_s.so.1" .
echo "031767c85871740fd715f983419092515f7107ab26db0c3048522fab78b60730  libgcc_s.so.1" | sha256sum -c -
cp "$sys/usr/share/doc/gcc-14-cross-base/copyright" python/licenses/libgcc.txt
python3 "$repo/tools/device/dev.py" airplay pack --runtime "$work" --file "$out"

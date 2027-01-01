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
    # Pin the runtime and its copyright file to the same Ubuntu archive snapshot.
    archive=https://snapshot.ubuntu.com/ubuntu/20261001T000000Z/pool/main/g/gcc-14-cross
    for pkg in libgcc-s1-arm64-cross gcc-14-cross-base; do
        curl -fsSL --retry 3 "$archive/${pkg}_14.2.0-4ubuntu2~24.04.1cross1_all.deb" -o "$pkg.deb"
    done
    sha256sum -c <<'HASHES'
be13b35e1c56c4158817e668f442a363db6f4e13b2ffed1ef6cf91df9961e35d  libgcc-s1-arm64-cross.deb
ed29eff7b53f6c6b10c42bb9539487d1867f119e84f5f678c02411a34b5c09f3  gcc-14-cross-base.deb
HASHES
    sys=$work/sys
    for f in ./*.deb; do dpkg-deb -x "$f" "$sys"; done
fi
cp "$sys/usr/aarch64-linux-gnu/lib/libgcc_s.so.1" .
echo "031767c85871740fd715f983419092515f7107ab26db0c3048522fab78b60730  libgcc_s.so.1" | sha256sum -c -
cp "$sys/usr/share/doc/gcc-14-cross-base/copyright" python/licenses/libgcc.txt
python3 "$repo/tools/device/dev.py" airplay pack --runtime "$work" --file "$out"

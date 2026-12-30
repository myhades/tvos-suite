#!/bin/sh
# Build a tvos-suite release into dist/: the IPK, sha256sums, Homebrew manifest, repo.json,
# description.html and the store icon. Usage: tools/release/build.sh   (REPO=owner/name to change the download URLs)
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIST=$ROOT/dist
mkdir -p "$ROOT/.preview/tmp"
STAGE=$(mktemp -d "$ROOT/.preview/tmp/ipk-XXXXXXXX")
trap 'rm -rf -- "$STAGE"' EXIT
rm -rf "$DIST"; mkdir -p "$DIST"

python3 "$ROOT/tools/release/stage.py" "$STAGE"

npx --yes -p @webos-tools/cli@3.2.6 ares-package --no-minify "$STAGE" -o "$DIST" >/dev/null
IPK=$(cd "$DIST" && ls *.ipk)
python3 "$ROOT/tools/device/check_ipk.py" "$DIST/$IPK"
(cd "$DIST" && shasum -a 256 "$IPK" > sha256sums)
python3 "$ROOT/tools/release/homebrew.py" "$DIST/$IPK"
echo "built: $(ls "$DIST")"

#!/bin/sh
# Invoked by the audio picker, never on the boot path.
set -eu
DATA=$(dirname "$0")
cd /mnt/lg/appstore/tvos-suite-airplay
export PYTHONDONTWRITEBYTECODE=1
exec /usr/lib64/ld-linux-aarch64.so.1 --library-path /usr/lib64:.:./python/lib \
    ./python/bin/python3.12 airplay.py --data "$DATA" "$@"

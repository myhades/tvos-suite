#!/bin/sh
# A broken update must never block webOS startup.
dir=/var/lib/tvos-suite/lifecycle
[ -f "$dir/transaction.json" ] || [ -f "$dir/removed.json" ] || [ ! -f /media/developer/apps/usr/palm/applications/io.github.myhades.tvossuite/app/main.qml ] || exit 0
engine="$dir/recover.py"
if [ -f "$dir/transaction.json" ] && [ -f "$dir/transaction.py" ]; then
    engine="$dir/transaction.py"
fi
[ -f "$engine" ] || exit 0
systemd-run --no-block --unit=tvos-suite-recovery --property=RuntimeMaxSec=300 /usr/bin/python3 -B "$engine" boot || :

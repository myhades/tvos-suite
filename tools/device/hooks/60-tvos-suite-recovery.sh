#!/bin/sh
# A broken update must never block webOS startup.
dir=/var/lib/tvos-suite/lifecycle
[ -f "$dir/transaction.json" ] || [ ! -f /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/main.qml ] || exit 0
engine="$dir/recover.py"
if [ -f "$dir/transaction.json" ] && [ -f "$dir/transaction.py" ]; then
    engine="$dir/transaction.py"
fi
systemd-run --no-block --unit=tvos-suite-recovery --property=RuntimeMaxSec=180 /usr/bin/python3 -B "$engine" boot || :

#!/bin/sh
# A broken update must never block webOS startup.
dir=/var/lib/tvos-suite/lifecycle
[ -f "$dir/transaction.json" ] || [ ! -f /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/main.qml ] || exit 0
systemd-run --no-block --unit=tvos-suite-recovery --property=RuntimeMaxSec=180 /usr/bin/python3 -B "$dir/recover.py" boot || :

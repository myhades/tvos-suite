#!/bin/sh
[ "$1" = transaction ] || [ ! -e /var/lib/tvos-suite/lifecycle/transaction.json ] || exit 0
[ -f /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/main.qml ] || exit 0
bridge=/media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/platform/webos/ha_bridge.py
[ -f "$bridge" ] || exit 0
systemd-run --no-block --unit=tvos-suite-companion --property=Restart=on-failure \
    --property=RestartSec=5 /usr/bin/python3 "$bridge" /var/lib/tvos-suite/companion

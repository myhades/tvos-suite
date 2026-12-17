#!/bin/sh
[ "$1" = transaction ] || [ ! -e /var/lib/tvos-suite/lifecycle/transaction.json ] || exit 0
[ -f /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/main.qml ] || exit 0
app=/media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/screensaver
[ -f "$app/snoopy/webos_service.py" ] || exit 0
systemd-run --no-block --unit=tvos-suite-snoopy --property=Restart=on-failure \
    --property=RestartSec=3 --property=WorkingDirectory="$app" \
    /usr/bin/python3 -B -m snoopy.webos_service

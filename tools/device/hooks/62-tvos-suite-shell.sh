#!/bin/sh
[ "$1" = transaction ] || [ ! -e /var/lib/tvos-suite/lifecycle/transaction.json ] || exit 0
[ -f /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/main.qml ] || exit 0
if [ -f /var/lib/tvos-suite/shell/selection.json ]; then
    systemd-run --no-block --unit=tvos-suite-shell --property=Restart=on-failure --property=RestartSec=3 /bin/sh /var/lib/tvos-suite/shell/home-service.sh
fi

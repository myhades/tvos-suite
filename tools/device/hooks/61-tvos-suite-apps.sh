#!/bin/sh
[ "$1" = transaction ] || [ ! -e /var/lib/tvos-suite/lifecycle/transaction.json ] || exit 0
[ -f /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/main.qml ] || exit 0
systemd-run --unit=tvos-suite-apps --no-block /bin/sh /var/lib/tvos-suite/apps-watch.sh

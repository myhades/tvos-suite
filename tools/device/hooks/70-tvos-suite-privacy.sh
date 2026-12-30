#!/bin/sh
[ ! -e /var/lib/tvos-suite/lifecycle/uninstall.json ] || exit 0
[ "$1" = transaction ] || [ ! -e /var/lib/tvos-suite/lifecycle/transaction.json ] || exit 0
[ -f /media/developer/apps/usr/palm/applications/io.github.myhades.tvossuite/app/main.qml ] || exit 0
dir=/var/lib/tvos-suite/privacy
[ -f "$dir/enabled" ] && [ ! -e "$dir/DISABLE" ] && [ -f "$dir/device_privacy.py" ] || exit 0
systemd-run --no-block --collect --unit=tvos-suite-privacy --property=RuntimeMaxSec=180 \
    /usr/bin/python3 "$dir/device_privacy.py" boot >/dev/null 2>&1 || :

#!/bin/sh
# Install the launcher inventory and content providers.
# Copy the app-list and icon helpers without enabling the Home takeover.
set -eu
APP=/media/developer/apps/usr/palm/applications/com.myhades.tvossuite
DATA=/var/lib/tvos-suite
HOOK=/var/lib/webosbrew/init.d/61-tvos-suite-apps
SNOOPY_HOOK=/var/lib/webosbrew/init.d/63-tvos-suite-snoopy
COMPANION_HOOK=/var/lib/webosbrew/init.d/64-tvos-suite-companion
mkdir -p "$DATA/screensaver/photos" "$DATA/screensaver/aerials" "$DATA/screensaver/thumbnails" /var/lib/webosbrew/init.d
watch_changed=0
cmp -s "$APP/app/platform/webos/apps-watch.sh" "$DATA/apps-watch.sh" || watch_changed=1
cmp -s "$APP/app/platform/webos/audio_routes.py" "$DATA/audio_routes.py" || watch_changed=1
cp "$APP/app/platform/webos/apps-watch.sh" "$DATA/apps-watch.sh"
cp "$APP/app/platform/webos/audio_routes.py" "$DATA/audio_routes.py"
cp "$APP/app/platform/webos/storeicons.py" "$DATA/storeicons.py"
cp "$APP/app/shelf/kodi.py" "$DATA/kodi.py"
cp "$APP/app/shelf/kodi_play.py" "$DATA/kodi_play.py"
cp "$APP/app/shelf/providers.py" "$DATA/providers.py"
cp "$APP/app/screensaver/download.py" "$DATA/aerial-download.py"
cp "$APP/app/screensaver/apple-root.pem" "$DATA/apple-root.pem"
cp "$APP/app/screensaver/aerials.json" "$DATA/aerials.json"
cat > "$HOOK" <<'EOF'
#!/bin/sh
systemd-run --unit=tvos-suite-apps --no-block /bin/sh /var/lib/tvos-suite/apps-watch.sh
EOF
chmod +x "$HOOK"
if ! systemctl is-active --quiet tvos-suite-apps.service; then
    sh "$HOOK"
elif [ "$watch_changed" -eq 1 ]; then
    systemctl restart tvos-suite-apps.service
fi

cat > "$SNOOPY_HOOK" <<'EOF'
#!/bin/sh
app=/media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/screensaver
[ -f "$app/snoopy/webos_service.py" ] || exit 0
systemd-run --no-block --unit=tvos-suite-snoopy --property=Restart=on-failure \
    --property=RestartSec=3 --property=WorkingDirectory="$app" \
    /usr/bin/python3 -B -m snoopy.webos_service
EOF
chmod +x "$SNOOPY_HOOK"
if systemctl is-active --quiet tvos-suite-snoopy.service; then
    systemctl restart tvos-suite-snoopy.service
else
    sh "$SNOOPY_HOOK"
fi

python3 "$APP/app/platform/webos/device_privacy.py" install || echo 'Privacy controls unavailable' >&2
cat > "$COMPANION_HOOK" <<'EOF'
#!/bin/sh
bridge=/media/developer/apps/usr/palm/applications/com.myhades.tvossuite/app/platform/webos/ha_bridge.py
[ -f "$bridge" ] || exit 0
systemd-run --no-block --unit=tvos-suite-companion --property=Restart=on-failure \
    --property=RestartSec=5 /usr/bin/python3 "$bridge" /var/lib/tvos-suite/companion
EOF
chmod +x "$COMPANION_HOOK"
if systemctl is-active --quiet tvos-suite-companion.service; then
    systemctl restart tvos-suite-companion.service
else
    sh "$COMPANION_HOOK"
fi

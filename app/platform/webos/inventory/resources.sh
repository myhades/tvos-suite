#!/bin/sh
DATA=/var/lib/tvos-suite
RESOURCES=/media/developer/apps/usr/palm/applications/io.github.myhades.tvossuite/app/platform/webos/maintenance/resources.py

refresh_shelf() (
  flock "$@" 6 || exit 1
  exec python3 "$DATA/shelf/providers.py"
) 6>/tmp/tvos-suite-shelf.lock
if [ "$1" = "--refresh-shelf" ]; then refresh_shelf; exit $?; fi

# Kodi receives focus after the QML launcher has saved a fresh play request. The foreground
# subscription also works on a clean install where "kodiPlay" has never been written.
kodi_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.applicationManager/getForegroundAppInfo '{"subscribe":true}' 2>/dev/null |
    while IFS= read -r line; do
      case "$line" in *'"org.xbmc.kodi"'*) python3 "$DATA/shelf/provider_kodi.py" --play ;; esac
    done
    sleep 1
  done
}

aerial_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"io.github.myhades.tvossuite","category":"tvos-suite","keys":["aerial"],"subscribe":true}' 2>/dev/null |
    while IFS= read -r line; do
      req=$(printf '%s\n' "$line" | sed -n 's/.*"aerial": *"\([A-Za-z0-9-]*:[0-9]*\)".*/\1/p')
      [ -n "$req" ] && [ "$req" != "$(cat "$DATA/screensaver/last-request" 2>/dev/null)" ] || continue
      case "${req%:*}" in
        Cities|Landscapes|Space|Underwater)
          ( flock -n 5 || exit 0; timeout 300 python3 "$DATA/aerials/download.py" "${req%:*}" "${req#*:}" "$DATA/aerials/catalog.json" "$DATA/screensaver/aerials" ) 5>"$DATA/screensaver/thumb-${req%:*}.lock" & ;;
        *) timeout 1650 python3 "$DATA/aerials/download.py" "${req%:*}" "${req#*:}" "$DATA/aerials/catalog.json" "$DATA/screensaver/aerials" ;;
      esac
      printf '%s\n' "$req" > "$DATA/screensaver/last-request"
    done
    sleep 2
  done
}
aerial_cancel_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"io.github.myhades.tvossuite","category":"tvos-suite","keys":["aerialCancel"],"subscribe":true}' 2>/dev/null |
    while IFS= read -r line; do
      token=$(printf '%s\n' "$line" | sed -n 's/.*"aerialCancel": *"\([0-9]*\)".*/\1/p')
      [ -n "$token" ] && [ "$token" != "$(cat "$DATA/screensaver/last-aerial-cancel" 2>/dev/null)" ] || continue
      if python3 "$DATA/aerials/download.py" cancel "$token" "$DATA/aerials/catalog.json" "$DATA/screensaver/aerials"; then
        printf '%s\n' "$token" > "$DATA/screensaver/last-aerial-cancel"
      fi
    done
    sleep 2
  done
}
shelf_cache_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"io.github.myhades.tvossuite","category":"tvos-suite","keys":["shelfCache"],"subscribe":true}' 2>/dev/null |
      python3 "$DATA/shelf/providers.py" --watch-cache
    sleep 2
  done
}
shelf_cache_watch &
aerial_watch &
aerial_cancel_watch &
kodi_watch &
next_catalog=0
while :; do
  while [ ! -s "$DATA/apps.json" ]; do sleep 2; done
  # The worker records the last attempt, including failures. Never delay the app list.
  now=$(date +%s)
  if [ "$now" -ge "$next_catalog" ] && [ -f "$RESOURCES" ]; then
    next_catalog=$((now + 3600))
    ( flock -n 9 || exit 0; timeout 45 python3 -B "$RESOURCES" ) 9>/tmp/tvos-suite-resources.lock &
  fi
  # Refresh personalized shelves independently of inventory changes, once per watch cycle.
  refresh_shelf -n &
  # The webOS shell builtin can return early when a background worker exits.
  /bin/sleep 300
done

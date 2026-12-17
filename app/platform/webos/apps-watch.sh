#!/bin/sh
# Keeps tvos-suite's app list current: follows SAM's listApps subscription and writes a compact copy to
# /var/lib/tvos-suite/apps.json whenever an app is installed, removed or updated. Each visible app's own icon and splash
# (including system apps and the hidden inputs and AirPlay) are copied into appicons/. App Store icons fetched by storeicons.py are
# added as storeTile. Started by the inventory service.
DATA=/var/lib/tvos-suite
OUT=$DATA/apps.json

write() (
  flock 7 || exit 1
  timeout 20 luna-send -n 1 luna://com.webos.applicationManager/listApps '{}' 2>/dev/null | python3 -c '
import json, os, shutil, sys, time
data = sys.argv[1]
icons = os.path.join(data, "appicons")
os.makedirs(icons, exist_ok=True)
apps = json.load(sys.stdin)["apps"]
keys = ("id", "title", "version", "vendor", "appsize", "iconColor", "folderPath", "visible", "systemApp", "defaultWindowType")

def copy(app, fields, name):
    """Copy the first existing image among `fields` to appicons/<name>.<ext>; return its path relative to data."""
    for field in fields:
        src = app.get(field)
        if not isinstance(src, str) or not src.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
            continue
        if not src.startswith("/"):
            src = os.path.join(app.get("folderPath", ""), src)
        if not os.path.isfile(src):
            continue
        dst = os.path.join(icons, name + os.path.splitext(src)[1].lower())
        if not os.path.isfile(dst) or os.path.getsize(dst) != os.path.getsize(src):
            shutil.copyfile(src, dst + ".tmp")
            os.replace(dst + ".tmp", dst)
        return os.path.relpath(dst, data)
    return None

try:
    store = json.load(open(os.path.join(data, "storeicons", "index.json")))
except Exception:
    store = {}

# Hidden LG apps tvos-suite still shows as tiles, with the TV own icons.
shown_hidden = {"com.webos.app.hdmi1", "com.webos.app.hdmi2", "com.webos.app.hdmi3", "com.webos.app.hdmi4", "airplay"}

out, keep = [], set()
for a in apps:
    entry = {k: a.get(k) for k in keys}
    if a.get("visible") or a["id"] in shown_hidden:
        entry["tileIcon"] = copy(a, ("extraLargeIcon", "largeIcon", "mediumLargeIcon", "icon"), a["id"])
        entry["tileBg"] = copy(a, ("splashBackground", "bgImage"), a["id"] + "-bg")
        keep.update(os.path.basename(p) for p in (entry["tileIcon"], entry["tileBg"]) if p)
    s = store.get(a["id"]) or {}
    if s.get("tile") and os.path.isfile(os.path.join(data, s["tile"])):
        entry["storeTile"] = s["tile"]
    out.append(entry)
for f in os.listdir(icons):  # uninstalled apps
    if f not in keep:
        os.remove(os.path.join(icons, f))
print(json.dumps({"ts": int(time.time() * 1000), "apps": out}, separators=(",", ":")))
' "$DATA" > "$OUT.tmp" 2>/dev/null && [ -s "$OUT.tmp" ] && mv -f "$OUT.tmp" "$OUT"
) 7>/tmp/tvos-suite-inventory.lock

# App Store icons in the background (one run at a time); new icons rewrite the list.
store() {
  [ -f "$DATA/storeicons.py" ] || return
  ( flock -n 8 || exit 0; python3 "$DATA/storeicons.py"; [ $? -eq 3 ] && write ) 8>/tmp/tvos-suite-store.lock &
}

# Settings > Apps > Update Icon Resources sends "*:<time>"; older launchers can also request "<app id>:<time>".
# Requests use settingsservice, category tvos-suite. The last one handled is kept
# in refetch.done, so renewing the subscription (which repeats the current value) doesn't refetch again.
refetch_status() {
  printf '%s %s\n' "$1" "$2" > "$DATA/refetch.status.tmp" && mv -f "$DATA/refetch.status.tmp" "$DATA/refetch.status"
}

refetch_icons() (
  flock -w 90 8 || exit 1
  timeout 600 python3 "$DATA/storeicons.py" --refetch "${1%%:*}"
  case $? in
    0) exit 0 ;;
    3) write ;;
    4) write && exit 4; exit 1 ;;
    *) exit 1 ;;
  esac
) 8>/tmp/tvos-suite-store.lock

handle_refetch() {
  [ -n "$1" ] && [ "$1" != "$(cat "$DATA/refetch.done" 2>/dev/null)" ] || return
  refetch_status "$1" running || return
  refetch_icons "$1"
  case $? in 0) state=updated ;; 4) state=partial ;; *) state=failed ;; esac
  refetch_status "$1" "$state" && printf '%s\n' "$1" > "$DATA/refetch.done"
}

refetch_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"com.myhades.tvossuite","category":"tvos-suite","keys":["refetch"],"subscribe":true}' 2>/dev/null |
    while read -r line; do
      req=$(echo "$line" | sed -n 's/.*"refetch": *"\([^"]*\)".*/\1/p')
      handle_refetch "$req"
    done
    sleep 1
  done
}

# Kodi receives focus after the QML launcher has saved a fresh play request. The foreground
# subscription also works on a clean install where "kodiPlay" has never been written.
kodi_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.applicationManager/getForegroundAppInfo '{"subscribe":true}' 2>/dev/null |
    while IFS= read -r line; do
      case "$line" in *'"org.xbmc.kodi"'*) python3 "$DATA/kodi_play.py" ;; esac
    done
    sleep 1
  done
}

# SAM restarts during boot leave the listApps subscription dangling until the 300 s timeout below:
# end it as soon as SAM's PID changes, and wait for SAM to answer before writing.
sam_pid() { systemctl show -p MainPID --value sam.service 2>/dev/null; }
apps_ready() { luna-send -n 1 luna://com.webos.applicationManager/listApps '{}' 2>/dev/null | grep -q '"apps"'; }
sam_guard() {
  p=$(sam_pid)
  while sleep 3; do
    n=$(sam_pid)
    if [ "$n" != "$p" ]; then p=$n; pkill -f 'luna-send -i luna://com.webos.applicationManager/listApps'; fi
  done
}

exec 9>/tmp/tvos-suite-apps-watch.lock
flock -n 9 || exit 0
aerial_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"com.myhades.tvossuite","category":"tvos-suite","keys":["aerial"],"subscribe":true}' 2>/dev/null |
    while IFS= read -r line; do
      req=$(printf '%s\n' "$line" | sed -n 's/.*"aerial": *"\([A-Za-z0-9-]*:[0-9]*\)".*/\1/p')
      [ -n "$req" ] && [ "$req" != "$(cat "$DATA/screensaver/last-request" 2>/dev/null)" ] || continue
      case "${req%:*}" in
        Cities|Landscapes|Space|Underwater)
          ( flock -n 5 || exit 0; timeout 300 python3 "$DATA/aerial-download.py" "${req%:*}" "${req#*:}" "$DATA/aerials.json" "$DATA/screensaver/aerials" ) 5>"$DATA/screensaver/thumb-${req%:*}.lock" & ;;
        *) timeout 1650 python3 "$DATA/aerial-download.py" "${req%:*}" "${req#*:}" "$DATA/aerials.json" "$DATA/screensaver/aerials" ;;
      esac
      printf '%s\n' "$req" > "$DATA/screensaver/last-request"
    done
    sleep 2
  done
}
aerial_cancel_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"com.myhades.tvossuite","category":"tvos-suite","keys":["aerialCancel"],"subscribe":true}' 2>/dev/null |
    while IFS= read -r line; do
      token=$(printf '%s\n' "$line" | sed -n 's/.*"aerialCancel": *"\([0-9]*\)".*/\1/p')
      [ -n "$token" ] && [ "$token" != "$(cat "$DATA/screensaver/last-aerial-cancel" 2>/dev/null)" ] || continue
      if python3 "$DATA/aerial-download.py" cancel "$token" "$DATA/aerials.json" "$DATA/screensaver/aerials"; then
        printf '%s\n' "$token" > "$DATA/screensaver/last-aerial-cancel"
      fi
    done
    sleep 2
  done
}
shelf_cache_watch() {
  while :; do
    timeout 300 luna-send -i luna://com.webos.settingsservice/getSystemSettings \
      '{"app_id":"com.myhades.tvossuite","category":"tvos-suite","keys":["shelfCache"],"subscribe":true}' 2>/dev/null |
      python3 "$DATA/providers.py" --watch-cache
    sleep 2
  done
}
shelf_cache_watch &
python3 "$DATA/audio_routes.py" &
aerial_watch &
aerial_cancel_watch &
refetch_watch &
kodi_watch &
sam_guard &
while :; do
  until apps_ready; do sleep 2; done
  write
  store
  # Refresh personalized shelves independently of inventory changes, once per watch cycle.
  ( flock -n 6 || exit 0; python3 "$DATA/providers.py" ) 6>/tmp/tvos-suite-shelf.lock &
  # One line per change after the initial list; re-write on each, and every 5 minutes (custom art changes too).
  timeout 300 luna-send -i luna://com.webos.applicationManager/listApps '{"subscribe":true}' 2>/dev/null |
  while read -r line; do
    case "$line" in *'"change"'*) write; store ;; esac
  done
done

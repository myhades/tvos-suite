#!/bin/sh
# Home uses SAM's default-app record and a system profile on supported firmware.
set -eu
app=/media/developer/apps/usr/palm/applications/com.myhades.tvossuite
src=$app/app/platform/webos
shell_dir=/var/lib/tvos-suite/shell
hook=/var/lib/webosbrew/init.d/62-tvos-suite-shell
unit=tvos-suite-shell.service

case ${1:-status} in
enable)
    if grep -q ' /usr/palm/applications/com.webos.app.home ' /proc/mounts; then
        echo 'Disable the active legacy LG Home mount before enabling this service.' >&2
        exit 1
    fi
    mkdir -p "$shell_dir" /var/lib/webosbrew/init.d
    chmod 700 "$shell_dir"
    for file in app_frames.py center_frames.py home_profile.py home_remote.py home_session.py saver_policy.py home-service.sh; do
        cp "$src/$file" "$shell_dir/$file.new"
        chmod 600 "$shell_dir/$file.new"
        mv "$shell_dir/$file.new" "$shell_dir/$file"
    done
    sh "$src/setup-inventory.sh"
    python3 "$shell_dir/home_profile.py" enable
    cat > "$hook.new" <<'END'
#!/bin/sh
if [ -f /var/lib/tvos-suite/shell/selection.json ]; then
    systemd-run --no-block --unit=tvos-suite-shell --property=Restart=on-failure --property=RestartSec=3 /bin/sh /var/lib/tvos-suite/shell/home-service.sh run
fi
END
    chmod 755 "$hook.new"
    mv "$hook.new" "$hook"
    if systemctl is-active --quiet "$unit"; then systemctl restart "$unit"; else sh "$hook"; fi
    ;;
run)
    [ -f "$shell_dir/selection.json" ] || exit 0
    python3 "$shell_dir/home_profile.py" boot
    [ -f "$shell_dir/selection.json" ] || exit 0
    exec python3 -u "$shell_dir/home_session.py"
    ;;
disable)
    if [ -f /var/lib/tvos-suite/privacy/device_privacy.py ]; then
        python3 /var/lib/tvos-suite/privacy/device_privacy.py disable || echo 'Check privacy controls' >&2
    fi
    systemctl stop "$unit" || :
    python3 "$shell_dir/home_profile.py" disable
    rm -f "$hook"
    ;;
status)
    python3 "$shell_dir/home_profile.py" status
    systemctl is-active "$unit"
    ;;
*) echo 'Usage: home-service.sh enable|disable|status' >&2; exit 2 ;;
esac

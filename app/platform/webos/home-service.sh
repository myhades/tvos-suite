#!/bin/sh
set -eu
shell_dir=/var/lib/tvos-suite/shell
[ -f "$shell_dir/selection.json" ] || exit 0
python3 "$shell_dir/home_profile.py" boot
[ -f "$shell_dir/selection.json" ] || exit 0
exec python3 -u "$shell_dir/home_session.py"

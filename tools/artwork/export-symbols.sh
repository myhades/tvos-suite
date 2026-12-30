#!/bin/bash
# Run on a Mac with a booted tvOS simulator, Xcode and Python 3.
# Pass a specific simulator UDID when multiple simulators are running.
set -euo pipefail
cd "$(dirname "$0")"
device=${1:-booted}
scratch=$(cd ../.. && pwd)/.preview/tmp
mkdir -p "$scratch"
work=$(mktemp -d "$scratch/symbols-XXXXXXXX")
app="$work/SymbolExport.app"
bundle="local.tvossuite.export.$(uuidgen)"
trap 'rm -rf "$work"' EXIT
mkdir "$app"
python3 symbols.py >"$app/names.txt"
xcrun --sdk appletvsimulator clang -fobjc-arc -target "$(uname -m)-apple-tvos17.0-simulator" \
  -isysroot "$(xcrun --sdk appletvsimulator --show-sdk-path)" -framework QuartzCore \
  -framework Foundation -framework CoreGraphics -framework UIKit SymbolExport.m -o "$app/SymbolExport"
cat > "$app/Info.plist" <<EOF
{ CFBundleIdentifier = "$bundle"; CFBundleExecutable = SymbolExport; CFBundleName = SymbolExport;
  CFBundlePackageType = APPL; CFBundleVersion = 1; UIDeviceFamily = (3); UILaunchScreen = {};
  UIApplicationSceneManifest = {UIApplicationSupportsMultipleScenes = NO;}; }
EOF
plutil -convert xml1 "$app/Info.plist"
codesign --force -s - "$app"
xcrun simctl install "$device" "$app"
trap 'xcrun simctl uninstall "$device" "$bundle"; rm -rf "$work"' EXIT
xcrun simctl launch "$device" "$bundle"
out="$(xcrun simctl get_app_container "$device" "$bundle" data)/tmp"
for i in {1..100}; do
    if [[ -f "$out/complete" ]]; then
        python3 symbols.py "$out"
        exit 0
    fi
    sleep .2
done
echo "Symbol export timed out" >&2
exit 1

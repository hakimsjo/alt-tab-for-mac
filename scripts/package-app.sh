#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release
bin_dir=$(swift build -c release --show-bin-path)

app="dist/Alt Tab for Mac.app"
helper="$app/Contents/Library/LoginItems/Alt Tab Login Helper.app"
mkdir -p "$app/Contents/MacOS" "$helper/Contents/MacOS"

install -m 755 "$bin_dir/AltTabForMac" "$app/Contents/MacOS/AltTabForMac"
install -m 755 "$bin_dir/ChromePreviewHost" "$app/Contents/MacOS/ChromePreviewHost"
install -m 755 "$bin_dir/AltTabLoginHelper" "$helper/Contents/MacOS/AltTabLoginHelper"
cp packaging/App-Info.plist "$app/Contents/Info.plist"
cp packaging/LoginHelper-Info.plist "$helper/Contents/Info.plist"

identity=${CODE_SIGN_IDENTITY:--}
codesign --force --sign "$identity" "$helper"
codesign --force --sign "$identity" "$app/Contents/MacOS/ChromePreviewHost"
codesign --force --sign "$identity" "$app"
printf 'Packaged %s\n' "$app"

#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
build_args=(-c release)
case "${1:-}" in
    "") ;;
    --universal-zip) build_args+=(--arch arm64 --arch x86_64) ;;
    *) printf 'Usage: %s [--universal-zip]\n' "$0" >&2; exit 2 ;;
esac
swift build "${build_args[@]}"
bin_dir=$(swift build "${build_args[@]}" --show-bin-path)

app="dist/Alt Tab for Mac.app"
helper="$app/Contents/Library/LoginItems/Alt Tab Login Helper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$helper/Contents/MacOS"

install -m 755 "$bin_dir/AltTabForMac" "$app/Contents/MacOS/AltTabForMac"
rm -f "$app/Contents/MacOS/ChromePreviewHost"
install -m 755 "$bin_dir/AltTabLoginHelper" "$helper/Contents/MacOS/AltTabLoginHelper"
cp packaging/App-Info.plist "$app/Contents/Info.plist"
cp packaging/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp packaging/LoginHelper-Info.plist "$helper/Contents/Info.plist"

identity=${CODE_SIGN_IDENTITY:--}
codesign --force --sign "$identity" "$helper"
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict --all-architectures "$app"
printf 'Packaged %s\n' "$app"

if [[ "${1:-}" == --universal-zip ]]; then
    for binary in "$app/Contents/MacOS/AltTabForMac" "$helper/Contents/MacOS/AltTabLoginHelper"; do
        for arch in arm64 x86_64; do
            minimum=$(vtool -arch "$arch" -show-build "$binary" | awk '$1 == "minos" {print $2}')
            if [[ "$minimum" != 12.0 ]]; then
                printf 'Expected macOS 12.0 minimum for %s (%s), found %s\n' "$binary" "$arch" "${minimum:-none}" >&2
                exit 1
            fi
        done
    done
    version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
    archive="Alt-Tab-for-Mac-${version}-universal.zip"
    (
        cd dist
        rm -f "$archive"
        ditto -c -k --sequesterRsrc --keepParent "${app##*/}" "$archive"
        shasum -a 256 "$archive" > "$archive.sha256"
    )
    printf 'Packaged dist/%s and its SHA-256 checksum\n' "$archive"
fi

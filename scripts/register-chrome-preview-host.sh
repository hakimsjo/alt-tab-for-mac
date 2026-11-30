#!/bin/bash
set -euo pipefail

if [[ $# != 2 || ! "$2" =~ ^[a-p]{32}$ ]]; then
    echo "Usage: $0 '/absolute/path/Alt Tab for Mac.app' extension-id" >&2
    exit 1
fi

host="$1/Contents/MacOS/ChromePreviewHost"
if [[ "$host" != /* || ! -x "$host" ]]; then
    echo "The app path must be absolute and contain the packaged ChromePreviewHost." >&2
    exit 1
fi

directory="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
mkdir -p "$directory"
manifest="$directory/com.alt_tab_for_mac.chrome_previews.json"
temporary=$(mktemp "$directory/.alt-tab-preview.XXXXXX")
trap 'rm -f "$temporary"' EXIT
/usr/bin/plutil -create xml1 "$temporary"
/usr/bin/plutil -insert name -string com.alt_tab_for_mac.chrome_previews "$temporary"
/usr/bin/plutil -insert description -string 'Alt Tab for Mac Chrome previews' "$temporary"
/usr/bin/plutil -insert type -string stdio "$temporary"
/usr/bin/plutil -insert path -string "$host" "$temporary"
/usr/bin/plutil -insert allowed_origins -json "[\"chrome-extension://$2/\"]" "$temporary"
/usr/bin/plutil -convert json "$temporary"
mv -f "$temporary" "$manifest"
printf 'Registered %s\n' "$manifest"

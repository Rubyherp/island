#!/bin/zsh
set -euo pipefail
APP="${1:-$HOME/Applications/Island.app}"
HOST="$APP/Contents/MacOS/IslandBrowserHost"
[[ -x "$HOST" ]] || { print -u2 "Build/install Island 1.11 or later first."; exit 1; }
MANIFEST_DIR="$HOME/Library/Application Support/Mozilla/NativeMessagingHosts"
mkdir -p "$MANIFEST_DIR"
# plutil handles spaces and escaping without interpolating JSON.
MANIFEST="$MANIFEST_DIR/local.island.firefox.json"
plutil -create xml1 "$MANIFEST"
plutil -insert name -string local.island.firefox "$MANIFEST"
plutil -insert description -string 'Island YouTube bridge' "$MANIFEST"
plutil -insert path -string "$HOST" "$MANIFEST"
plutil -insert type -string stdio "$MANIFEST"
plutil -insert allowed_extensions -json '["firefox@island.local"]' "$MANIFEST"
plutil -convert json "$MANIFEST"
chmod 600 "$MANIFEST"
print 'Native host installed. In Firefox, open about:debugging#/runtime/this-firefox and load Browser/Firefox/manifest.json as a temporary add-on.'

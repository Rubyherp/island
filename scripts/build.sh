#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
# One source of truth for the version: version.env, bumped by scripts/release.sh.
source ./version.env
# Signing identity. A stable local certificate keeps the Accessibility grant across rebuilds,
# because macOS then keys the permission to the certificate instead of the binary hash — with
# ad-hoc signing every build gets a new hash and the grant silently stops matching.
# Without the identity (fresh clone, another Mac, contributor) this falls back to ad-hoc: the
# app still runs, it just needs the permission granted again after each build.
SIGN_ID="${ISLAND_SIGN_ID:-Island Local Signing}"
if security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$SIGN_ID\""; then
    SIGN="$SIGN_ID"
else
    SIGN="-"
    SIGN_ID="ad-hoc"
fi
APP="${1:-$PWD/build/Island.app}"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp Assets/Island.icns "$APP/Contents/Resources/Island.icns"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$PWD/build/ModuleCache" Sources/*.swift -parse-as-library -O -o "$APP/Contents/MacOS/Island" -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio -framework QuartzCore -framework Accelerate -framework QuickLookUI -framework QuickLookThumbnailing -framework EventKit
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -O Browser/Host/main.swift -o "$APP/Contents/MacOS/IslandBrowserHost"
codesign --force --sign "$SIGN" "$APP/Contents/MacOS/IslandBrowserHost"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Island</string>
<key>CFBundleIdentifier</key><string>local.island.desktop</string>
<key>CFBundleName</key><string>Island</string>
<key>CFBundleVersion</key><string>${ISLAND_BUILD}</string>
<key>CFBundleShortVersionString</key><string>${ISLAND_VERSION}</string>
<key>CFBundleIconFile</key><string>Island</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Island controls playback and displays the current track from Music or Spotify.</string>
<key>NSAudioCaptureUsageDescription</key><string>Island analyzes your music player’s audio in memory to animate the beat-reactive visualizer. Audio is never saved or sent anywhere. Your microphone is not used.</string>
<key>NSCalendarsUsageDescription</key><string>Island shows your next meeting in the notch. It reads event titles, times, and locations and never changes your calendar.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Island shows your next meeting in the notch. It reads event titles, times, and locations and never changes your calendar.</string>
<key>NSRemindersUsageDescription</key><string>Island shows incomplete reminders and lets you mark them complete from the notch. It never edits titles, due dates, or lists.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Island shows incomplete reminders and lets you mark them complete from the notch. It never edits titles, due dates, or lists.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --sign "$SIGN" "$APP"
printf 'Built %s (signed: %s)\n' "$APP" "$SIGN_ID"

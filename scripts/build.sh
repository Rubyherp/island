#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
# One source of truth for the version: version.env, bumped by scripts/release.sh.
source ./version.env
APP="${1:-$PWD/build/Island.app}"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp Assets/Island.icns "$APP/Contents/Resources/Island.icns"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$PWD/build/ModuleCache" Sources/*.swift -parse-as-library -O -o "$APP/Contents/MacOS/Island" -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio -framework QuartzCore -framework Accelerate -framework QuickLookUI -framework QuickLookThumbnailing
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -O Browser/Host/main.swift -o "$APP/Contents/MacOS/IslandBrowserHost"
codesign --force --sign - "$APP/Contents/MacOS/IslandBrowserHost"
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
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --sign - "$APP"
printf 'Built %s\n' "$APP"

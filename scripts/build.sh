#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
# One source of truth for the version: version.env, bumped by scripts/release.sh.
source ./version.env
# The identity line is only useful if it can name the exact commit. A dirty tree is called out,
# so a build that is not what was committed never claims to be.
ISLAND_COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain 2>/dev/null | head -1)" ]]; then ISLAND_COMMIT="${ISLAND_COMMIT}-dirty"; fi

# Two ways to build.
#
#   local   what you run all day. Signed with a stable local certificate so the
#           permission grants survive rebuilds, no hardened runtime, no notary.
#   release what ships. Requires a Developer ID Application certificate, turns on
#           the hardened runtime with Resources/Island.entitlements, timestamps the
#           signature, and refuses to fall back to the local certificate — a
#           release that silently degrades is worse than one that fails.
MODE="${ISLAND_BUILD_MODE:-local}"
case "$MODE" in
    local|release) ;;
    *) printf 'Unknown ISLAND_BUILD_MODE: %s (expected local or release)\n' "$MODE" >&2; exit 2 ;;
esac

APP="${1:-$PWD/build/Island.app}"

if [[ "$MODE" == "release" ]]; then
    SIGN_ID="${ISLAND_SIGN_ID:-}"
    if [[ -z "$SIGN_ID" ]]; then
        printf 'Release build needs ISLAND_SIGN_ID set to a "Developer ID Application" identity.\n' >&2
        printf 'List what this Mac has with: security find-identity -v -p codesigning\n' >&2
        printf 'One-time setup is in docs/RELEASE.md. Nothing was written.\n' >&2
        exit 1
    fi
    if ! security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$SIGN_ID\""; then
        printf 'No such signing identity in the keychain: %s\n' "$SIGN_ID" >&2
        exit 1
    fi
    if [[ "$SIGN_ID" != "Developer ID Application"* ]]; then
        printf 'Not a Developer ID Application identity: %s\n' "$SIGN_ID" >&2
        printf 'Release builds are notarized by Apple, which only accepts Developer ID.\n' >&2
        exit 1
    fi
else
    # A stable certificate keys the permission to the certificate instead of the
    # binary hash; ad-hoc signing gives every build a new hash and the grants stop
    # matching. Fresh clones and other Macs get ad-hoc and re-grant once.
    SIGN_ID="${ISLAND_SIGN_ID:-Island Local Signing}"
    if ! security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$SIGN_ID\""; then
        SIGN_ID="ad-hoc"
    fi
fi
SIGN="$SIGN_ID"
[[ "$SIGN_ID" == "ad-hoc" ]] && SIGN="-"

sign_path() {
    if [[ "$MODE" == "release" ]]; then
        codesign --force --timestamp --options runtime \
            --entitlements Resources/Island.entitlements --sign "$SIGN" "$1"
    else
        codesign --force --sign "$SIGN" "$1"
    fi
}

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp Assets/Island.icns "$APP/Contents/Resources/Island.icns"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$PWD/build/ModuleCache" Sources/*.swift -parse-as-library -O -o "$APP/Contents/MacOS/Island" -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio -framework QuartzCore -framework Accelerate -framework QuickLookUI -framework QuickLookThumbnailing -framework EventKit -framework ScreenCaptureKit -framework CoreMedia -framework AVFoundation -framework Vision -framework PDFKit -framework CoreWLAN
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -O Browser/Host/main.swift -o "$APP/Contents/MacOS/IslandBrowserHost"
sign_path "$APP/Contents/MacOS/IslandBrowserHost"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Island</string>
<key>CFBundleIdentifier</key><string>local.island.desktop</string>
<key>CFBundleName</key><string>Island</string>
<key>CFBundleVersion</key><string>${ISLAND_BUILD}</string>
<key>CFBundleShortVersionString</key><string>${ISLAND_VERSION}</string>
<key>IslandCommit</key><string>${ISLAND_COMMIT}</string>
<key>CFBundleIconFile</key><string>Island</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>Island ${ISLAND_VERSION} — built locally, not notarized by Apple.</string>
<key>NSAppleEventsUsageDescription</key><string>Island controls playback and displays the current track from Music or Spotify.</string>
<key>NSAudioCaptureUsageDescription</key><string>Island analyzes your music player’s audio in memory to animate the beat-reactive visualizer. Audio is never saved or sent anywhere. Your microphone is not used.</string>
<key>NSCalendarsUsageDescription</key><string>Island shows your next meeting in the notch. It reads event titles, times, and locations and never changes your calendar.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Island shows your next meeting in the notch. It reads event titles, times, and locations and never changes your calendar.</string>
<key>NSRemindersUsageDescription</key><string>Island shows incomplete reminders and lets them be marked complete from the notch. It never edits titles, due dates, or lists.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Island shows incomplete reminders and lets them be marked complete from the notch. It never edits titles, due dates, or lists.</string>
<key>NSCameraUsageDescription</key><string>Island shows an on-demand camera mirror in the notch when you open Mirror mode. Video is never recorded or sent anywhere.</string>
<key>NSMicrophoneUsageDescription</key><string>Island shows a live microphone level meter while Mirror mode is open so you can check your audio before a call.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"
sign_path "$APP"
printf 'Built %s (signed: %s, mode: %s)\n' "$APP" "$SIGN_ID" "$MODE"

#!/bin/zsh
# Sends a signed release build to Apple, waits for the verdict, then staples the
# ticket so the app opens on a Mac that has never seen it.
#
#   ./scripts/notarize.sh [path/to/Island.app]
#
# Needs a Developer ID Application signature on the bundle and a stored notary
# credential profile (one-time, in docs/RELEASE.md). Apple is the only party who
# can notarize; without that credential this script stops before uploading.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-/private/tmp/island-release/Island.app}"
PROFILE="${ISLAND_NOTARY_PROFILE:-island-notary}"

if [[ ! -d "$APP" ]]; then
    printf 'No app at %s — build it first.\n' "$APP" >&2
    exit 1
fi

authority=$(codesign -dv --verbose=4 "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)
if [[ "$authority" != "Developer ID Application"* ]]; then
    printf 'This bundle is not signed with a Developer ID (%s).\n' "${authority:-ad-hoc}" >&2
    printf 'Notarization only accepts Developer ID signatures; build with ISLAND_BUILD_MODE=release.\n' >&2
    exit 1
fi
if ! codesign -d --entitlements :- "$APP" 2>/dev/null | grep -q 'com.apple.security.automation.apple-events'; then
    printf 'The Apple Events entitlement is missing — Music and Spotify control would be blocked\n' >&2
    printf 'by the hardened runtime. Did the build skip Resources/Island.entitlements?\n' >&2
    exit 1
fi
if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    printf 'No notary credential profile named "%s".\n' "$PROFILE" >&2
    printf 'One-time setup:\n  xcrun notarytool store-credentials %s --apple-id <id> --team-id <team> --password <app-specific-password>\n' "$PROFILE" >&2
    printf 'Details in docs/RELEASE.md.\n' >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
zip="$work/Island-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist").zip"
printf 'Zipping %s\n' "$APP"
ditto -c -k --keepParent "$APP" "$zip"

printf 'Submitting to Apple (this usually takes a minute)\n'
if ! xcrun notarytool submit "$zip" --keychain-profile "$PROFILE" --wait; then
    printf 'Apple rejected the submission — the log above says why.\n' >&2
    exit 1
fi

printf 'Stapling the ticket\n'
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

printf 'Asking Gatekeeper\n'
spctl --assess --type execute -vv "$APP"

printf '\nNotarized and stapled: %s\n' "$APP"

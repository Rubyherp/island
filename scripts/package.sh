#!/bin/zsh
# Packages a built Island.app as Island-<version>.zip with a SHA256SUMS beside it.
#
#   ./scripts/package.sh build/Island.app dist
#
# stdout is the zip's path and nothing else, so a release job can capture it.
# The version comes from the app's own Info.plist: the bundle is the thing being shipped, so it
# is what names the artifact.
set -euo pipefail

if [[ $# -ne 2 ]]; then
    printf 'usage: %s <path/to/Island.app> <out-dir>\n' "${0:t}" >&2
    exit 2
fi

# Both arguments are meant relative to the caller, so they are resolved before moving.
app="${1:A}"
out="${2:A}"
cd "${0:A:h:h}"

if [[ ! -d "$app" ]]; then
    printf 'No app bundle at %s. Run ./scripts/build.sh first.\n' "$app" >&2
    exit 1
fi
plist="$app/Contents/Info.plist"
if [[ ! -f "$plist" ]]; then
    printf '%s has no Contents/Info.plist, so it is not an app bundle.\n' "$app" >&2
    exit 1
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist" 2>/dev/null || true)"
if [[ -z "$version" ]]; then
    printf '%s has no CFBundleShortVersionString, so the zip cannot be named for a version.\n' "$plist" >&2
    exit 1
fi

mkdir -p "$out"
zip="$out/Island-${version}.zip"
# A stale zip left beside a fresh SHA256SUMS is a pair nobody can verify, so both go first.
rm -f "$zip" "$out/SHA256SUMS"
# A half-written zip has to fail with nothing to download, not sit there looking packageable.
trap 'rm -f "$zip"' ERR
# ditto keeps the bundle's metadata and symlinks intact; zip -r does not.
ditto -c -k --keepParent --norsrc "$app" "$zip"
# Written from inside the directory so the entry is a bare filename and `shasum -c` works there.
( cd "$out" && shasum -a 256 "Island-${version}.zip" > SHA256SUMS )

signed_with="$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=\(.*\)$/\1/p' | head -1)"
# Lowercased: a notarized app prints `source=Notarized Developer ID`, capital N, so a
# case-sensitive match would call every notarized build unnotarized.
verdict="$(spctl -a -vvv "$app" 2>&1 || true)"
notarized=false
[[ "${verdict:l}" == *notarized* ]] && notarized=true

size="$(du -h "$zip" | cut -f1 | tr -d ' ')"
printf 'packaged %s (%s, signed: %s, notarized: %s)\n' "$zip" "$size" "${signed_with:-none}" "$notarized" >&2
printf '%s\n' "$zip"

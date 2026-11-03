#!/bin/zsh
# Signs nothing and builds nothing — it reads the bundle and reports what macOS
# will actually see. Run it after a build, and after a release, and compare.
#
#   ./scripts/verify-signing.sh [path/to/Island.app]
#   ./scripts/verify-signing.sh --find-developer-id    # print the identity, if any
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "${1:-}" == "--find-developer-id" ]]; then
    identity=$(security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Developer ID Application[^"]*\)".*/\1/p' | head -1)
    [[ -n "$identity" ]] || exit 1
    printf '%s\n' "$identity"
    exit 0
fi

APP="${1:-build/Island.app}"
if [[ ! -d "$APP" ]]; then
    printf 'No app at %s — build it first.\n' "$APP" >&2
    exit 1
fi

fail=0
say() { printf '%-22s %s\n' "$1" "$2"; }

printf '\n%s\n' "$(basename "$APP")"

if codesign --verify --deep --strict "$APP" 2>/dev/null; then
    say "signature" "valid"
else
    say "signature" "INVALID"; fail=1
fi

details=$(codesign -dv --verbose=4 "$APP" 2>&1 || true)
identifier=$(printf '%s\n' "$details" | sed -n 's/^Identifier=//p' | head -1)
authority=$(printf '%s\n' "$details" | sed -n 's/^Authority=//p' | head -1)
team=$(printf '%s\n' "$details" | sed -n 's/^TeamIdentifier=//p' | head -1)
flags=$(printf '%s\n' "$details" | sed -n 's/^CodeDirectory .*flags=//p' | head -1)

say "bundle id" "$identifier"
say "authority" "${authority:-none (ad-hoc)}"
say "team" "${team:-none}"
if [[ "$flags" == *runtime* ]]; then
    say "hardened runtime" "yes"
else
    say "hardened runtime" "no (local build)"
fi

# The designated requirement is what a permission grant is remembered against.
# A certificate-based requirement survives rebuilds; a cdhash-based one does not.
req=$(codesign -d -r- "$APP" 2>/dev/null | sed -n 's/^designated => //p' || true)
say "requirement" "${req:-unknown}"
if [[ "$req" == *"certificate"* ]]; then
    say "permissions" "keyed to the certificate — survive rebuilds"
elif [[ "$req" == *cdhash* || -z "$req" ]]; then
    say "permissions" "keyed to the binary hash — reset on every build"; fail=1
fi

entitlements=$(codesign -d --entitlements - "$APP" 2>/dev/null | grep -o '<key>[^<]*</key>' | sed 's/<[^>]*>//g' | tr '\n' ' ' || true)
say "entitlements" "${entitlements:-none}"

# Gatekeeper only vouches for notarized Developer ID builds; a local build is
# expected to be rejected, so this is reported rather than failed on.
if spctl --assess --type execute "$APP" >/dev/null 2>&1; then
    say "gatekeeper" "accepted (notarized)"
else
    say "gatekeeper" "rejected (not notarized — expected locally)"
fi

printf '\n'
if (( fail )); then
    printf 'One or more checks failed.\n' >&2
    exit 1
fi
printf 'Signing looks right.\n'

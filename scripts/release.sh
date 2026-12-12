#!/bin/zsh
# Bumps the version everywhere it lives, promotes the changelog, then verifies the result.
#
#   ./scripts/release.sh 1.13.0              # bump + test + build, leaves the commit to you
#   ./scripts/release.sh 1.13.0 --commit     # also commit and tag v1.13.0
#
# The version lives in exactly two places now: version.env (which build.sh reads into the bundle)
# and the README badge. The Settings footer reads the bundle, so it cannot drift.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-}"
commit="${2:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'usage: ./scripts/release.sh <major.minor.patch> [--commit]\n' >&2
    exit 1
fi

source ./version.env
if [[ "$version" == "$ISLAND_VERSION" ]]; then
    printf 'Already at %s — nothing to do.\n' "$version" >&2
    exit 1
fi

build=$((ISLAND_BUILD + 1))
printf 'ISLAND_VERSION=%s\nISLAND_BUILD=%s\n' "$version" "$build" > version.env
printf 'Bumped %s (%s) -> %s (%s)\n' "$ISLAND_VERSION" "$ISLAND_BUILD" "$version" "$build"

python3 - "$version" <<'PY'
import datetime, pathlib, re, sys

version = sys.argv[1]
today = datetime.date.today().isoformat()

readme = pathlib.Path("README.md")
text = readme.read_text()
before = text
# Both forms the README has used: a badge in the header, and a plain sentence.
text = re.sub(r"<code>v\d+\.\d+\.\d+</code>", f"<code>v{version}</code>", text)
text = re.sub(r"(Current version: )\d+\.\d+\.\d+", rf"\g<1>{version}", text)
if text == before:
    sys.exit("README.md has no version string to bump — add a <code>vX.Y.Z</code> badge or a “Current version:” line")
readme.write_text(text)
print("README: version string updated")

changelog = pathlib.Path("CHANGELOG.md")
text = changelog.read_text()
if f"## [{version}]" in text:
    sys.exit(f"CHANGELOG.md already has a {version} section")
if "## [Unreleased]" not in text:
    sys.exit("CHANGELOG.md has no [Unreleased] section to promote")
# The pending entries become this release: a new heading goes directly under Unreleased.
text = text.replace("## [Unreleased]\n", f"## [Unreleased]\n\n## [{version}] — {today}\n", 1)
changelog.write_text(text)
print(f"CHANGELOG: promoted [Unreleased] to [{version}] — {today}")
PY

printf '\nVerifying…\n'
./scripts/test-compile.sh
./scripts/test.sh
./scripts/test-layout.sh
./scripts/test-mixer.sh
./scripts/test-weather.sh
./scripts/test-shelf.sh
./scripts/test-access.sh
./scripts/test-hud.sh
./scripts/test-updates.sh
./scripts/test-diagnostics.sh
./scripts/test-surfaces.sh
./scripts/test-clipboard.sh
./scripts/test-clipboard-images.sh
./scripts/test-downloads.sh

# A release is notarized when this Mac holds a Developer ID, and built for local
# use when it does not — never silently half of both.
release_app=/private/tmp/island-release/Island.app
if identity=$(./scripts/verify-signing.sh --find-developer-id); then
    printf 'Developer ID found: %s\n' "$identity"
    ISLAND_SIGN_ID="$identity" ISLAND_BUILD_MODE=release ./scripts/build.sh "$release_app"
    ./scripts/notarize.sh "$release_app"
    ./scripts/verify-signing.sh "$release_app"
else
    printf 'No Developer ID certificate on this Mac, so this build cannot be notarized.\n'
    printf 'It is signed for local use; docs/RELEASE.md has the one-time setup.\n'
    ./scripts/build.sh "$release_app"
    ./scripts/verify-signing.sh "$release_app"
fi
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$release_app/Contents/Info.plist"

if [[ "$commit" == "--commit" ]]; then
    git add -A
    git commit -q -m "Release $version"
    git tag -a "v$version" -m "Island $version"
    printf '\nCommitted and tagged v%s. Push, then publish the download with:\n  git push && git push --tags\n  ./scripts/publish.sh --publish\n' "$version"
else
    printf '\nFiles changed. To finish:\n  git add -A && git commit -m "Release %s" && git tag -a v%s -m "Island %s"\n' "$version" "$version" "$version"
fi

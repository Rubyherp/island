#!/bin/zsh
# Packages the built app as the release GitHub offers, and optionally publishes it.
#
#   ./scripts/publish.sh                 # package + checksum, print what would be published
#   ./scripts/publish.sh --publish       # also create the GitHub release for the tag
#
# Run ./scripts/release.sh <version> --commit first: this script never invents a version or a tag
# that does not exist in the repository.
set -euo pipefail
cd "$(dirname "$0")/.."

publish=false
[[ "${1:-}" == "--publish" ]] && publish=true

source ./version.env
tag="v${ISLAND_VERSION}"
app=/private/tmp/island-release/Island.app
out=/private/tmp/island-publish
zip="$out/Island-${ISLAND_VERSION}.zip"

if ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    printf 'No %s tag in this repository. Run ./scripts/release.sh %s --commit first.\n' "$tag" "$ISLAND_VERSION" >&2
    exit 1
fi
if [[ ! -d "$app" ]]; then
    printf 'No build at %s. Run ./scripts/release.sh to produce one.\n' "$app" >&2
    exit 1
fi

built="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")"
if [[ "$built" != "$ISLAND_VERSION" ]]; then
    printf 'Built app is %s but version.env says %s. Rebuild before publishing.\n' "$built" "$ISLAND_VERSION" >&2
    exit 1
fi

mkdir -p "$out"
rm -f "$zip" "$out/SHA256SUMS"
# ditto keeps the bundle's metadata and symlinks intact; zip -r does not.
ditto -c -k --keepParent --norsrc "$app" "$zip"
( cd "$out" && shasum -a 256 "$(basename "$zip")" > SHA256SUMS )

# The notes are the changelog section for this version, so nothing is written twice.
notes="$out/notes.md"
python3 - "$ISLAND_VERSION" "$notes" <<'PY'
import pathlib, sys
version, out = sys.argv[1], sys.argv[2]
text = pathlib.Path("CHANGELOG.md").read_text()
marker = f"## [{version}]"
start = text.find(marker)
if start == -1:
    sys.exit(f"CHANGELOG.md has no {version} section")
end = text.find("\n## ", start + len(marker))
section = text[start:end if end != -1 else len(text)].strip()
body = section.split("\n", 1)[1].strip() if "\n" in section else ""
pathlib.Path(out).write_text(body + "\n")
PY

signed_with="$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=\(.*\)$/\1/p' | head -1)"
notarized=false
if spctl -a -vvv "$app" 2>&1 | grep -q "notarized"; then notarized=true; fi

# The page is what a downloader reads, so the install step belongs in the notes, not only in
# this script's output.
{
    printf '\n---\n\n## Install\n\n'
    printf '1. Download `Island-%s.zip` and unzip it.\n' "$ISLAND_VERSION"
    printf '2. Drag `Island.app` to `/Applications`.\n'
    printf '3. Open it. Island lives in the menu bar and in the notch.\n\n'
    printf 'Verify the download with `shasum -a 256 -c SHA256SUMS`.\n'
    if ! $notarized; then
        printf '\nThis build is signed locally but **not notarized by Apple**, so macOS refuses the first launch. Clear the quarantine bit once:\n\n'
        printf '```sh\nxattr -dr com.apple.quarantine /Applications/Island.app\n```\n'
    fi
} >> "$notes"

size="$(du -h "$zip" | cut -f1 | tr -d ' ')"
printf 'Packaged %s (%s, signed: %s, notarized: %s)\n' "$zip" "$size" "${signed_with:-none}" "$notarized"

if ! $notarized; then
    printf '\nThis build is not notarized, so anyone downloading it has to clear the quarantine bit:\n'
    printf '  xattr -dr com.apple.quarantine /Applications/Island.app\n'
fi

if ! $publish; then
    printf '\nDry run. To publish %s with these notes:\n  ./scripts/publish.sh --publish\n' "$tag"
    exit 0
fi

# A GitHub release points at a tag that exists on the remote; a local tag alone would fail late.
if ! git ls-remote --tags origin "$tag" 2>/dev/null | grep -q "refs/tags/$tag"; then
    printf 'The %s tag is not on the remote yet. Push it first:\n  git push origin %s\n' "$tag" "$tag" >&2
    exit 1
fi

if gh release view "$tag" >/dev/null 2>&1; then
    printf '\n%s already exists; uploading the assets to it.\n' "$tag"
    gh release upload "$tag" "$zip" "$out/SHA256SUMS" --clobber
else
    gh release create "$tag" "$zip" "$out/SHA256SUMS" \
        --title "Island ${ISLAND_VERSION}" \
        --notes-file "$notes"
fi
printf '\nPublished: %s\n' "$(gh release view "$tag" --json url -q .url)"

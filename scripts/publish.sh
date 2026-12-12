#!/bin/zsh
# Packages the built app as the release GitHub offers, and optionally publishes it.
#
#   ./scripts/publish.sh                 # package + checksum, print what would be published
#   ./scripts/publish.sh --publish       # also create the GitHub release for the tag
#   ./scripts/publish.sh --publish --force   # replace the assets of an existing release
#
# The bundle must name the commit the tag points at, not merely carry its version number.
#
# Run ./scripts/release.sh <version> --commit first: this script never invents a version or a tag
# that does not exist in the repository.
set -euo pipefail
cd "$(dirname "$0")/.."

publish=false
force=false
for arg in "$@"; do
    case "$arg" in
        --publish) publish=true ;;
        --force)   force=true ;;
        *) printf 'Unknown argument: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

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

# The version string alone cannot tell the tag apart from the commits after it, so a build from
# a tree five commits past v1.14.0 would publish itself as 1.14.0 and replace the real asset.
# build.sh stamps the commit it built; this requires it to be the commit the tag points at.
built_commit="$(/usr/libexec/PlistBuddy -c "Print :IslandCommit" "$app/Contents/Info.plist" 2>/dev/null || true)"
if [[ -z "$built_commit" ]]; then
    printf 'The built app carries no IslandCommit, so it cannot be matched to %s. Rebuild with ./scripts/build.sh.\n' "$tag" >&2
    exit 1
fi
if [[ "$built_commit" == *-dirty ]]; then
    printf 'The build came from a dirty tree (%s). Commit the tree and rebuild before publishing.\n' "$built_commit" >&2
    exit 1
fi
tag_commit="$(git rev-parse --short "${tag}^{commit}")"
if [[ "$built_commit" != "$tag_commit" ]]; then
    printf 'Built app is commit %s but %s is commit %s.\n' "$built_commit" "$tag" "$tag_commit" >&2
    printf 'Build from the tag before publishing: git checkout %s && ./scripts/build.sh %s\n' "$tag" "$app" >&2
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
    # Replacing an asset someone already downloaded leaves them holding a checksum that no longer
    # matches; that is a decision, not a convenience.
    if ! $force; then
        printf '\n%s already exists. Replacing a published asset breaks the checksum anyone already has.\n' "$tag" >&2
        printf 'Pass --force to replace it:\n  ./scripts/publish.sh --publish --force\n' >&2
        exit 1
    fi
    printf '\n%s already exists; uploading the assets to it.\n' "$tag"
    gh release upload "$tag" "$zip" "$out/SHA256SUMS" --clobber
else
    gh release create "$tag" "$zip" "$out/SHA256SUMS" \
        --title "Island ${ISLAND_VERSION}" \
        --notes-file "$notes"
fi
printf '\nPublished: %s\n' "$(gh release view "$tag" --json url -q .url)"

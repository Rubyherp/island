#!/bin/zsh
# Packages the built app as the release GitHub offers, and optionally publishes it.
#
#   ./scripts/publish.sh                 # package + checksum, print what would be published
#   ./scripts/publish.sh --publish       # also create the GitHub release for the tag
#   ./scripts/publish.sh --publish --force   # replace the assets of a published release
#
# The bundle must name the commit the tag points at, not merely carry its version number.
#
# Run ./scripts/release.sh <version> --commit first: this script never invents a version or a tag
# that does not exist in the repository.
#
# The tag-triggered release workflow does the same steps on a runner and leaves a draft. This
# script is the offline path: same packaging, same notes, done on the Mac that built the app.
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
# Packaging and notes live in their own scripts because the release workflow needs exactly the
# same two things; a second copy here is how the two paths drift apart.
zip="$(./scripts/package.sh "$app" "$out")"
notes="$out/notes.md"
./scripts/release-notes.sh "$app" "$ISLAND_VERSION" "$notes"

# Lowercased: notarized apps print `source=Notarized Developer ID` with a capital N.
notarized=false
if [[ "$(spctl -a -vvv "$app" 2>&1 || true)" == *[Nn]otarized* ]]; then notarized=true; fi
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

state="$(gh release view "$tag" --json isDraft --jq '.isDraft' 2>/dev/null || echo missing)"
case "$state" in
    missing)
        gh release create "$tag" "$zip" "$out/SHA256SUMS" \
            --title "Island ${ISLAND_VERSION}" \
            --notes-file "$notes"
        ;;
    true)
        # A draft is not a download yet — CI leaves one, and re-running must not need --force.
        printf '\n%s exists as a draft; replacing its assets.\n' "$tag"
        gh release upload "$tag" "$zip" "$out/SHA256SUMS" --clobber
        gh release edit "$tag" --title "Island ${ISLAND_VERSION}" --notes-file "$notes"
        ;;
    false)
        # Replacing an asset someone already downloaded leaves them holding a checksum that no
        # longer matches; that is a decision, not a convenience.
        if ! $force; then
            printf '\n%s is already published. Replacing its assets breaks the checksum anyone already has.\n' "$tag" >&2
            printf 'Pass --force to replace it:\n  ./scripts/publish.sh --publish --force\n' >&2
            exit 1
        fi
        printf '\n%s is already published; replacing its assets because --force was given.\n' "$tag"
        gh release upload "$tag" "$zip" "$out/SHA256SUMS" --clobber
        ;;
esac
printf '\nRelease: %s\n' "$(gh release view "$tag" --json url --jq .url)"

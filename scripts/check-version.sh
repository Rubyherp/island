#!/bin/zsh
# Checks that version.env, the README version string and the newest CHANGELOG section agree.
# Read-only and argument-free; `release.sh` is the only thing that should bump a version, so this
# catches the hand edit that moved one of the three and forgot the others.
#
#   ./scripts/check-version.sh
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {  # <what> <expected> <found> <file>
    printf 'check-version: %s — expected %s, found %s (%s)\n' "$1" "$2" "$3" "$4" >&2
    exit 1
}

for file in version.env README.md CHANGELOG.md; do
    [[ -f "$file" ]] || fail "input" "$file to exist" "no such file" "$file"
done

# Read one assignment out of version.env rather than sourcing it — a typo then reports a bad
# value instead of running whatever the file happens to say. Trailing whitespace is dropped.
value() {
    grep -E "^$1=" version.env | tail -n 1 | cut -d= -f2- | tr -d '[:space:]' || true
}

version=$(value ISLAND_VERSION)
build=$(value ISLAND_BUILD)
printf '%s' "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' \
    || fail "version" "a semver like 1.14.0" "${version:-<empty>}" "version.env"
printf '%s' "$build" | grep -qE '^[1-9][0-9]*$' \
    || fail "build number" "a positive integer" "${build:-<empty>}" "version.env"

# The README has carried two forms: the header badge and a plain sentence. Either may be absent,
# but one has to be there and every form present has to match.
readme_badge=$(awk '
    match($0, /<code>v[0-9]+\.[0-9]+\.[0-9]+<\/code>/) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^<code>v/, "", s); sub(/<\/code>$/, "", s)
        print s; exit
    }' README.md)
readme_line=$(awk '
    match($0, /Current version: [0-9]+\.[0-9]+\.[0-9]+/) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^Current version: /, "", s)
        print s; exit
    }' README.md)

[[ -n "$readme_badge" || -n "$readme_line" ]] \
    || fail "readme version" "$version" "no version string" "README.md"
[[ -z "$readme_badge" || "$readme_badge" == "$version" ]] \
    || fail "readme badge" "$version" "$readme_badge" "README.md"
[[ -z "$readme_line" || "$readme_line" == "$version" ]] \
    || fail "readme version line" "$version" "$readme_line" "README.md"

# The newest release is the first `## [X.Y.Z]` heading; `## [Unreleased]` may sit above it.
# Its body has to be non-empty — a heading with nothing under it is a release with no notes.
changelog=$(awk '
    !heading && /^## \[[0-9]+\.[0-9]+\.[0-9]+\]/ {
        match($0, /[0-9]+\.[0-9]+\.[0-9]+/)
        heading = NR
        version = substr($0, RSTART, RLENGTH)
        next
    }
    heading && /^## / { exit }
    heading && NF { body = 1 }
    END { printf "%s %d\n", version, (body == 1) }
' CHANGELOG.md)
changelog_version=${changelog% *}
changelog_body=${changelog##* }

[[ -n "$changelog_version" ]] \
    || fail "changelog heading" "a released ## [$version] section" "no versioned heading" "CHANGELOG.md"
[[ "$changelog_version" == "$version" ]] \
    || fail "changelog newest section" "$version" "$changelog_version" "CHANGELOG.md"
[[ "$changelog_body" == 1 ]] \
    || fail "changelog body" "at least one entry under [$version]" "empty section" "CHANGELOG.md"

# Branch builds pass a branch name here; only a tag has something to compare against.
ref="${GITHUB_REF_NAME:-}"
if [[ -n "$ref" && "$ref" == v* && "$ref" != "v$version" ]]; then
    fail "tag" "v$version" "$ref" "GITHUB_REF_NAME"
fi

printf 'PASS: version.env, README and CHANGELOG agree on %s\n' "$version"

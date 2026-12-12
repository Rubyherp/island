#!/bin/zsh
# Cuts the release notes for one version: the CHANGELOG section, an install block, and — when the
# build is not notarized — the step that clears the quarantine bit.
#
# WHY a script instead of a block inside publish.sh: publish.sh feeds `gh release create
# --notes-file` and CI posts the same text elsewhere. Two copies of this wording drift the moment
# one of them is edited, so there is one cutter and both call it.
#
# Read-only apart from <out-file>: no network, no git, no writes anywhere else.
#
#   ./scripts/release-notes.sh build/Island.app 1.14.0 out/notes.md
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

usage() {
    # ZSH_ARGZERO, not $0: inside a function $0 is the function's own name.
    printf 'usage: %s <path/to/Island.app> <version> <out-file>\n' "${ZSH_ARGZERO:t}" >&2
    exit 2
}
(( $# == 3 )) || usage
app="$1"
version="$2"
out="$3"

changelog="$root/CHANGELOG.md"
[[ -f "$changelog" ]] || { printf 'release-notes: %s is missing\n' "$changelog" >&2; exit 1; }

# The section body, heading excluded. Matching is on the literal `## [<version>]` prefix plus a
# following space or end of line, so `1.13.1` cannot claim `1.13.10`'s section. Trailing blank
# lines are trimmed here because the install block is appended with its own spacing. Exit 3 says
# the heading itself was absent, which is a different mistake from a heading with nothing under it.
body=""
body_rc=0
body=$(awk -v want="## [$version]" '
    /^## / {
        if (on) exit
        if (substr($0, 1, length(want)) == want &&
            (length($0) == length(want) || substr($0, length(want) + 1, 1) == " ")) { on = 1; next }
    }
    on {
        n++
        line[n] = $0
        if ($0 ~ /[^[:space:]]/) { if (!first) first = n; last = n }
    }
    END {
        if (!on) exit 3
        for (i = first; first && i <= last; i++) print line[i]
    }
' "$changelog") || body_rc=$?

if (( body_rc == 3 )); then
    printf 'release-notes: CHANGELOG.md has no %s section\n' "$version" >&2
    exit 1
fi
(( body_rc == 0 )) || { printf 'release-notes: could not read %s\n' "$changelog" >&2; exit 1; }
[[ -n "$body" ]] || { printf 'release-notes: CHANGELOG.md has an empty %s section\n' "$version" >&2; exit 1; }

# spctl asks Gatekeeper what it would make of a downloader's copy. Captured rather than piped so a
# nonzero verdict (expected for an unnotarized build) cannot mask the match. Lowercased first: a
# notarized app prints `source=Notarized Developer ID`, capital N, so a case-sensitive test would
# call every notarized build unnotarized and hand its readers a step they do not need. Missing
# bundle => not notarized, which is the answer that shows the extra step.
verdict="$(spctl -a -vvv "$app" 2>&1 || true)"
notarized=false
[[ "${verdict:l}" == *notarized* ]] && notarized=true

# What a downloader reads is this text, not the script's output, so the install step lives here.
mkdir -p "${out:h}"
{
    printf '%s\n' "$body"
    printf '\n---\n\n## Install\n\n'
    printf '1. Download `Island-%s.zip` and unzip it.\n' "$version"
    printf '2. Drag `Island.app` to `/Applications`.\n'
    printf '3. Open it. Island lives in the menu bar and in the notch.\n\n'
    printf 'Verify the download with `shasum -a 256 -c SHA256SUMS`.\n'
    if ! $notarized; then
        printf '\nThis build is **not notarized by Apple**, so macOS refuses the first launch. Clear the quarantine bit once:\n\n'
        printf '```sh\nxattr -dr com.apple.quarantine /Applications/Island.app\n```\n'
    fi
} > "$out"

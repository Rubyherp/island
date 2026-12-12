#!/bin/zsh
# Fails when the version disagrees with itself.
#
# WHY: the version lives in three places at once — version.env (build.sh reads it into
# the bundle), the README badge (what the download page shows), and the CHANGELOG
# heading (what the release notes claim). scripts/release.sh moves all three in one
# step, and nothing detects the case where one of them is left behind: a merged branch,
# a hand edit, or a release interrupted between two writes. A stale badge publishes a
# wrong number; a missing heading hides the release from the notes. This check makes
# that divergence a build failure instead of something a reader notices weeks later.
#
# WHY no git here: CI checks out a single commit, without tags (and often shallow and
# detached), so `git describe` / `git tag` say nothing useful there — a tag-based check
# would pass on a developer's Mac and fail in CI on the very same tree. Everything below
# reads the working tree only. No network, no writes, no python3.
#
#   ./scripts/check-version.sh                                # check the repo you are in
#   ISLAND_REPO_ROOT=/tmp/copy ./scripts/check-version.sh     # check a copy, e.g. in tests
set -euo pipefail

root="${ISLAND_REPO_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"

checks=0
failed=0
ok() { printf 'ok   %s\n' "$1"; checks=$((checks + 1)); }
fail() {
    printf 'FAIL %s: %s\n' "$1" "$2"
    checks=$((checks + 1))
    failed=$((failed + 1))
}

# Print the value of KEY= in a KEY=value file, empty when the key is absent.
env_value() {
    awk -v key="$1" 'index($0, key "=") == 1 { print substr($0, length(key) + 2); exit }' "$2"
}

version=""
build=""

# 1. version.env defines both keys and holds a usable semver.
if [[ ! -f "$root/version.env" ]]; then
    fail "version.env" "missing at $root/version.env"
else
    version=$(env_value ISLAND_VERSION "$root/version.env")
    build=$(env_value ISLAND_BUILD "$root/version.env")
    problems=()
    [[ -n "$version" ]] || problems+=("does not define ISLAND_VERSION")
    [[ -n "$build" ]] || problems+=("does not define ISLAND_BUILD")
    if [[ -n "$version" && ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        problems+=("ISLAND_VERSION='$version' is not major.minor.patch")
        version=""
    fi
    if (( ${#problems} == 0 )); then
        ok "version.env: ISLAND_VERSION=$version ISLAND_BUILD=$build"
    else
        # A missing build number still leaves the version usable, so the README and
        # CHANGELOG checks below run instead of all four collapsing into one report.
        fail "version.env" "${(j:; :)problems}"
    fi
fi

# 2. The README badge says the same version. release.sh rewrites `<code>vX.Y.Z</code>`,
# so anything matching that shape is a badge that must agree — including a wrong one.
if [[ -z "$version" ]]; then
    fail "README.md badge" "cannot verify without a valid ISLAND_VERSION in version.env"
elif [[ ! -f "$root/README.md" ]]; then
    fail "README.md badge" "missing at $root/README.md"
else
    badge_values=()
    while IFS= read -r value; do
        [[ -n "$value" ]] && badge_values+=("$value")
    done < <(grep -o '<code>v[^<]*</code>' "$root/README.md" 2>/dev/null \
        | sed -e 's|^<code>v||' -e 's|</code>$||')

    if (( ${#badge_values} == 0 )); then
        fail "README.md badge" "no <code>vX.Y.Z</code> badge found (expected <code>v$version</code>)"
    elif [[ "${(j: :)${(u)badge_values}}" == "$version" ]]; then
        ok "README.md badge: v$version"
    else
        fail "README.md badge" "says v${(j: , :)${(u)badge_values}} but version.env says $version"
    fi
fi

# 3. CHANGELOG has a released section for this version — release.sh promotes
# [Unreleased] into exactly this heading, so its absence means the release was never
# recorded even though the version was bumped.
escaped_version=${version//./\\.}
if [[ -z "$version" ]]; then
    fail "CHANGELOG.md heading" "cannot verify without a valid ISLAND_VERSION in version.env"
elif [[ ! -f "$root/CHANGELOG.md" ]]; then
    fail "CHANGELOG.md heading" "missing at $root/CHANGELOG.md"
elif grep -q "^## \[${escaped_version}\]" "$root/CHANGELOG.md"; then
    ok "CHANGELOG.md heading: ## [$version]"
else
    fail "CHANGELOG.md heading" "no released section heading '## [$version]'"
fi

# 4. [Unreleased] still exists. release.sh promotes *that* section; without it a release
# silently drops the pending notes and the next entries land nowhere.
if [[ ! -f "$root/CHANGELOG.md" ]]; then
    fail "CHANGELOG.md [Unreleased]" "missing at $root/CHANGELOG.md"
elif grep -q '^## \[Unreleased\]' "$root/CHANGELOG.md"; then
    ok "CHANGELOG.md [Unreleased]: present"
else
    fail "CHANGELOG.md [Unreleased]" "no '## [Unreleased]' heading to hold pending entries"
fi

printf 'summary: %d/%d checks passed\n' "$((checks - failed))" "$checks"
(( failed == 0 )) || exit 1
exit 0

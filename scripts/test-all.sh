#!/bin/zsh
# The single list of this repo's verification steps. CI and release.sh both call this, so a suite
# added here cannot be missing from the other — that drift is what this script exists to stop.
# test-compile.sh runs first and is not counted: it typechecks the whole shipping configuration
# once, where each suite compiles only the subset of Sources it needs.
set -euo pipefail
cd "$(dirname "$0")/.."

# set -e does not fire for a command failing inside a loop or a list, so every step is guarded
# explicitly — the message names the suite that broke instead of dying silently.
run() {
    "$@" || {
        printf 'FAIL: %s exited %s\n' "$1" "$?" >&2
        exit 1
    }
}

run ./scripts/test-compile.sh

# Globs expand sorted, so the suites run in name order. test-compile.sh has already run, and this
# script matches its own test-*.sh glob — it is skipped by resolved path, not by name, so a
# symlinked or renamed copy cannot quietly re-enter the runner.
suites=()
for script in ./scripts/test.sh ./scripts/test-*.sh; do
    if [[ ${script:t} == test-compile.sh || ${script:A} == ${0:A} ]]; then
        continue
    fi
    suites+=("$script")
done

# No capture, no pipe: each suite's own output reaches the terminal as it runs, and its exit
# status stays its own.
for suite in "${suites[@]}"; do
    run "$suite"
done

printf 'PASS: %d suites green\n' "${#suites}"

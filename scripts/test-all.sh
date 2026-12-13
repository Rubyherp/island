#!/bin/zsh
# The whole Island gate in one command: the shipping-configuration typecheck, then all
# thirteen test suites, tallied so one red suite does not hide the other twelve.
#
# The typecheck comes first because the suites cannot see the app as it ships. Island.swift's
# @main and the first-run refreshes in Model.swift and Reminders.swift sit behind
# `#if !ISLAND_LAYOUT_TESTS`; test-layout.sh is the only suite that defines
# ISLAND_LAYOUT_TESTS, and the other twelve compile subsets of Sources rather than the whole
# app. So a broken entry point or a broken launch-time refresh typechecks clean in every
# suite and only shows up as a bundle that dies on first launch. This step is the single
# place that compiles Sources/*.swift under the configuration that actually ships — same
# target, same frameworks as the one swiftc line in scripts/build.sh.
#
# The suite list is spelled out instead of globbed for the same kind of reason: `test-*.sh`
# does not match `test.sh`, so a glob skips the Core suite and the gate goes green having
# never run the core rules. Naming each script also makes adding a suite a deliberate edit
# here rather than an accident of a filename, and keeps the run order stable across macOS
# filesystem ordering surprises.
#
# Deliberately `set -uo pipefail` without `-e`: a failing suite must not abort the run. The
# gate reports every red suite in a single pass, and its status is the tally at the end.
# Each suite is captured into a variable and its real exit code read from `$?` immediately —
# never piped through tail/head/grep, which would report the filter's status and turn a
# mid-run failure green. The tail is only ever printed, after the status is known.
set -uo pipefail
cd "$(dirname "$0")/.."

mkdir -p build/ModuleCache

# Last 15 lines of a captured run, indented. Purely cosmetic: the status was taken above,
# so this cannot influence the verdict.
show_tail() {
    print -r -- "$1" | tail -n 15 | sed 's/^/     /'
}

# How many checkpoints a suite actually reached: one count per line starting with PASS.
# A suite that dies halfway prints some PASS lines and then fails; the count makes that
# visible next to the FAIL.
count_pass() {
    local -i n=0
    local line
    for line in "${(@f)1}"; do
        [[ "$line" == PASS* ]] && (( n++ ))
    done
    print -r -- "$n"
}

# --- Step 0: the shipping typecheck -------------------------------------------------------
# -parse-as-library and no -D ISLAND_LAYOUT_TESTS is what makes this the shipped shape;
# a main-actor/@main mistake or a stale call in a launch path fails here and nowhere else.
# -warnings-as-errors because the tree is at zero: a new warning is a defect nobody read, and
# build.sh compiles the same sources with -O, where a warning is just as easy to ignore.
tc_out=$(xcrun swiftc -typecheck -parse-as-library -warnings-as-errors -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "$PWD/build/ModuleCache" Sources/*.swift \
    -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio \
    -framework QuartzCore -framework Accelerate -framework QuickLookUI \
    -framework QuickLookThumbnailing -framework EventKit -framework ScreenCaptureKit \
    -framework CoreMedia -framework AVFoundation -framework Vision -framework PDFKit \
    -framework CoreWLAN 2>&1)
tc_rc=$?
if (( tc_rc == 0 )); then
    printf 'ok   %-22s (compiles as it ships, @main included)\n' 'typecheck'
else
    printf 'FAIL %-22s rc=%d\n' 'typecheck' "$tc_rc"
    show_tail "$tc_out"
fi

# --- The thirteen suites ------------------------------------------------------------------
suites=(
    test.sh
    test-access.sh
    test-clipboard-images.sh
    test-clipboard.sh
    test-diagnostics.sh
    test-downloads.sh
    test-hud.sh
    test-layout.sh
    test-mixer.sh
    test-shelf.sh
    test-surfaces.sh
    test-updates.sh
    test-weather.sh
)

passed=0
failed=0
failed_names=()

for name in "${suites[@]}"; do
    out=$(./scripts/"$name" 2>&1)
    rc=$?
    if (( rc == 0 )); then
        printf 'ok   %-22s (%d PASS checkpoints)\n' "$name" "$(count_pass "$out")"
        (( passed++ ))
    else
        printf 'FAIL %-22s rc=%d\n' "$name" "$rc"
        show_tail "$out"
        (( failed++ ))
        failed_names+=("$name")
    fi
done

# --- Verdict ------------------------------------------------------------------------------
printf '\n%d passed, %d failed of %d\n' "$passed" "$failed" "${#suites[@]}"
if (( tc_rc == 0 )); then
    printf 'shipping typecheck: ok\n'
else
    printf 'shipping typecheck: FAILED (rc=%d)\n' "$tc_rc"
fi

if (( failed > 0 || tc_rc != 0 )); then
    (( ${#failed_names} )) && printf 'red: %s\n' "${(j:, :)failed_names}"
    exit 1
fi

printf 'gate passed\n'
exit 0

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The shipping configuration: every source, no test define, no test main. Each of the thirteen
# suites compiles a subset of Sources, or defines ISLAND_LAYOUT_TESTS — which is exactly the
# switch that excludes @main and the first-run refreshes. A typo there used to pass all of them.
xcrun swiftc -typecheck -parse-as-library \
    -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "$PWD/build/ModuleCache" \
    Sources/*.swift \
    -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio \
    -framework QuartzCore -framework Accelerate -framework QuickLookUI \
    -framework QuickLookThumbnailing -framework EventKit -framework ScreenCaptureKit \
    -framework CoreMedia -framework AVFoundation -framework Vision -framework PDFKit \
    -framework CoreWLAN
printf 'PASS: the shipping configuration typechecks (Sources/*.swift, no test define)\n'

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The diagnostics wording only: no AppKit, no window, no tap is opened.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/DiagnosticsRules.swift Tests/DiagnosticsTests.swift \
    -o build/diagnostics-tests
build/diagnostics-tests

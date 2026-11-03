#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# Shelf rules only: no drag, no window, no thumbnail. Files are made in a
# temporary folder and removed again.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/ShelfRules.swift Tests/ShelfTests.swift -o build/shelf-tests
build/shelf-tests

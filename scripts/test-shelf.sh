#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# Shelf rules only: no drag, no window, no thumbnail. Files are made in a
# temporary folder and removed again. Core.swift comes along because the batch
# summary formats its total through DownloadRules.bytesText — without it this
# suite stops compiling, which is how the release path caught it.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Core.swift Sources/ShelfRules.swift Tests/ShelfTests.swift -o build/shelf-tests
build/shelf-tests

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The download rules and a real folder scan, against a temporary directory.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Core.swift Sources/Downloads.swift Tests/DownloadTests.swift -o build/download-tests
build/download-tests

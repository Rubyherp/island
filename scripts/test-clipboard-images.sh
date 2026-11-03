#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# Images in the history, against a private pasteboard and a temporary folder.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Clipboard.swift Tests/ClipboardImageTests.swift -o build/clipboard-image-tests \
    -framework AppKit
build/clipboard-image-tests

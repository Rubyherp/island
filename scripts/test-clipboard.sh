#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The clipboard's rules and storage, against a private pasteboard and a
# temporary file. The real pasteboard is never read or written.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Clipboard.swift Tests/ClipboardTests.swift -o build/clipboard-tests \
    -framework AppKit
build/clipboard-tests

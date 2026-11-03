#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The grant rules only. EventKit is linked for its status enum; no store is
# created and no permission is requested.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Core.swift Sources/Bluetooth.swift Sources/SpectrumAnalyzer.swift \
    Sources/AccessRules.swift Tests/AccessTests.swift -o build/access-tests \
    -framework EventKit
build/access-tests

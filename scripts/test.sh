#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun swiftc -module-cache-path build/ModuleCache Sources/Core.swift Sources/ShelfRules.swift Sources/Bluetooth.swift Sources/SpectrumAnalyzer.swift Tests/CoreTests.swift -framework CoreWLAN -o build/core-tests
build/core-tests

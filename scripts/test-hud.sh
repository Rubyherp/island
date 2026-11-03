#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The overlay's rules only: key decoding, what the tap swallows, and what each
# card reports. No window is created and no key is pressed.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/HUDRules.swift Sources/HUD.swift Tests/HUDTests.swift -o build/hud-tests \
    -framework AppKit -framework SwiftUI -framework CoreGraphics
build/hud-tests

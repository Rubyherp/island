#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun swiftc -D ISLAND_LAYOUT_TESTS -module-cache-path build/ModuleCache Sources/*.swift Tests/PanelLayoutTests.swift -o build/panel-layout-tests -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio -framework QuartzCore -framework Accelerate -framework QuickLookUI -framework QuickLookThumbnailing -framework EventKit
build/panel-layout-tests

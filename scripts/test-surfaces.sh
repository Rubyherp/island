#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# One island per display: placement, mirror and overlay targets, no AppKit.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/IslandSurfaces.swift Tests/SurfaceTests.swift \
    -o build/surface-tests
build/surface-tests

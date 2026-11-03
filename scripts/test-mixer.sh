#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# The mixer's rules only: the app's Core Audio code is linked for the types it
# declares, never exercised. Nothing here opens an audio device.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Core.swift Sources/Bluetooth.swift Sources/SpectrumAnalyzer.swift \
    Sources/MixerRules.swift Sources/AppVolume.swift \
    Tests/MixerTests.swift -o build/mixer-tests \
    -framework AppKit -framework CoreAudio
build/mixer-tests

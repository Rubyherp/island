#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# Weather payloads only: the rules that turn Open-Meteo JSON into the snapshot.
# No request is made and no view is built.
xcrun swiftc -module-cache-path build/ModuleCache \
    Sources/Core.swift Sources/Bluetooth.swift Sources/SpectrumAnalyzer.swift \
    Sources/WeatherRules.swift \
    Tests/WeatherTests.swift -o build/weather-tests
build/weather-tests

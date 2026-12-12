import Foundation

@main
struct CoreTests {
    static func main() throws {
        assert(QuickControl.normalizedOrder(["output", "output", "unknown", "volume"]) == ["output", "volume", "focus", "awake", "shortcuts"])
        // System HUD: one key press is one sixteenth of the range, clamped at both ends.
        assert(HUDStep.step(0, up: true) == 6.25)
        assert(HUDStep.step(0, up: false) == 0, "A key press at silence cannot go negative")
        assert(HUDStep.step(100, up: true) == 100, "A key press at full volume stays at full volume")
        assert(HUDStep.step(100, up: false) == 93.75)
        assert(HUDStep.step(6.25, up: false) == 0)
        assert(HUDStep.step(50, up: true) == 56.25 && HUDStep.step(56.25, up: false) == 50, "Steps round-trip")
        assert(HUDStep.step(46.0175, up: true) == 50, "Off-grid hardware values snap to the nearest stop")
        assert(HUDStep.step(99.9, up: true) == 100)
        assert(HUDStep.step(-4, up: true) == 6.25 && HUDStep.step(140, up: false) == 93.75, "Out-of-range readings are clamped")
        print("PASS: HUD volume/brightness steps, grid snapping, clamping at both ends")
        // Identity: a version alone cannot tell two builds apart, so the build and commit are
        // shown when they are known and quietly dropped when they are not.
        assert(BuildIdentity.line(version: "1.13.4", build: "23", commit: "a1b2c3d") == "1.13.4 (23) · a1b2c3d")
        assert(BuildIdentity.line(version: "1.13.4", build: "23", commit: "") == "1.13.4 (23)")
        assert(BuildIdentity.line(version: "1.13.4", build: "23", commit: "unknown") == "1.13.4 (23)")
        assert(BuildIdentity.line(version: "1.13.4", build: "", commit: "a1b2c3d-dirty") == "1.13.4 · a1b2c3d-dirty")
        assert(BuildIdentity.line(version: "", build: "", commit: "") == "dev", "A bare source build still names itself")
        print("PASS: the build identity names version, build and commit, and never invents one")
        tickSchedule()
        print("PASS: one clock owes each job its own cadence, runs a missed job once, and owes nothing while asleep")
        // Bluetooth route changes already have a connect/disconnect HUD; don't stack a card.
        assert(!OutputAnnouncement.shouldEmitCard(bluetoothRoute: true, hudEnabled: true),
               "AirPods connect must not also emit a Sound output card")
        assert(OutputAnnouncement.shouldEmitCard(bluetoothRoute: true, hudEnabled: false),
               "With Island HUDs off, the card is the only announcement")
        assert(OutputAnnouncement.shouldEmitCard(bluetoothRoute: false, hudEnabled: true),
               "Wired and built-in route changes still get a card")
        print("PASS: Bluetooth route changes collapse into the Bluetooth HUD")
        // Haptic gate: the hover preview must never buzz, only the full panel.
        assert(ExpansionFeedback.taps(previous: .compact, next: .preview) == false)
        assert(ExpansionFeedback.taps(previous: .preview, next: .compact) == false)
        assert(ExpansionFeedback.taps(previous: .compact, next: .full))
        assert(ExpansionFeedback.taps(previous: .full, next: .compact))
        assert(ExpansionFeedback.taps(previous: .preview, next: .full))
        assert(ExpansionFeedback.taps(previous: .full, next: .preview), "Leaving the full panel still taps")
        print("PASS: expansion haptic fires only for the full panel, never for the hover preview")
        var activity = FocusSession()
        assert(!activity.hasActivity)
        let activityStart = Date(timeIntervalSince1970: 1000)
        activity.toggle(now: activityStart)
        assert(activity.hasActivity)
        activity.toggle(now: activityStart.addingTimeInterval(10))
        assert(!activity.running && activity.hasActivity, "Paused progress stays available beside music")
        activity.reset(minutes: 25); assert(!activity.hasActivity)
        let analyzer = SpectrumAnalyzer()
        let silence = [Float](repeating: 0, count: SpectrumAnalyzer.size)
        assert(analyzer.consume(silence, sampleRate: 48000)!.allSatisfy { $0 == 0 })
        for frequency in [90.0, 1000.0, 8000.0] {
            let meter = SpectrumAnalyzer()
            let tone = (0..<SpectrumAnalyzer.size).map { Float(0.5 * sin(2 * Double.pi * frequency * Double($0) / 48000)) }
            let bands = meter.consume(tone, sampleRate: 48000)!
            let peak = bands.indices.max(by: { bands[$0] < bands[$1] })!
            assert(frequency >= SpectrumAnalyzer.edges[peak] && frequency < SpectrumAnalyzer.edges[peak + 1], "Tone must appear in its measured frequency band")
            assert(bands[peak] > 0.5)
            var decayed = bands
            for _ in 0..<20 { decayed = meter.consume(silence, sampleRate: 48000)! }
            assert(decayed.allSatisfy { $0 == 0 }, "Silence must settle to zero")
        }
        let splitMeter = SpectrumAnalyzer()
        assert(splitMeter.consume(Array(silence.prefix(1000)), sampleRate: 44100) == nil)
        assert(splitMeter.consume(Array(silence.prefix(1048)), sampleRate: 44100) != nil)
        print("PASS: real PCM frequency bands, silence, release decay and split audio buffers")
        let preset = FocusPreset(id: "test", name: "  ", minutes: -4).validated
        assert(preset.name == "Focus" && preset.minutes == 1)
        assert(FocusPreset(id: "test", name: String(repeating: "x", count: 40), minutes: 999).validated.minutes == 180)
        assert(FocusPreset(id: "test", name: String(repeating: "x", count: 40), minutes: 999).validated.name.count == 18)
        assert(FocusPreset.defaults(focusMinutes: 45).map(\.minutes) == [5, 45, 50])
        var immediateHover = HoverIntent()
        assert(immediateHover.action(inside: false, expanded: true, held: false, hoverEnabled: true, now: 1, openDelay: 0, closeDelay: 0) == false)
        assert(immediateHover.action(inside: false, expanded: true, held: true, hoverEnabled: true, now: 2, openDelay: 0, closeDelay: 0) == nil)
        print("PASS: preset bounds, migration defaults, instant exit and pinned hold")
        var hover = HoverIntent()
        func action(_ inside: Bool, _ expanded: Bool, _ held: Bool, _ time: Double, enabled: Bool = true) -> Bool? {
            hover.action(inside: inside, expanded: expanded, held: held, hoverEnabled: enabled, now: time, openDelay: 0.2, closeDelay: 0.7)
        }
        assert(action(true, false, false, 0) == nil)
        assert(action(false, false, false, 0.1) == nil)
        assert(action(true, false, false, 0.2) == nil) // fast pass must not open
        assert(action(true, false, false, 0.41) == true)
        assert(action(false, true, false, 1) == nil)
        assert(action(true, true, false, 1.3) == nil) // reenter cancels dismissal
        assert(action(false, true, false, 2) == nil)
        assert(action(false, true, false, 2.71) == false)
        assert(action(false, true, true, 3) == nil) // pin / drag / typing holds
        assert(action(false, true, false, 4) == nil) // a full delay after release
        assert(action(false, true, false, 4.71) == false)
        hover.suppressUntilExit = true
        assert(action(true, false, false, 5) == nil)
        assert(action(true, false, false, 6) == nil) // explicit close cannot reopen in place
        assert(action(false, false, false, 7) == nil)
        assert(action(true, false, false, 8) == nil)
        assert(action(true, false, false, 8.3) == true)
        hover = HoverIntent()
        assert(action(true, false, false, 9, enabled: false) == nil)
        assert(action(true, false, false, 10, enabled: false) == nil)
        assert(CompactBounce.opensOnHover(hoverEnabled: true, hoverBounce: false))
        assert(!CompactBounce.opensOnHover(hoverEnabled: true, hoverBounce: true),
               "Bounce-on-hover mode suppresses automatic hover expansion")
        assert(!CompactBounce.opensOnHover(hoverEnabled: false, hoverBounce: false))
        assert(CompactBounce.isBounced(inside: true, presentation: .compact, dropTarget: false, hoverBounce: true, suppressUntilExit: false))
        assert(!CompactBounce.isBounced(inside: false, presentation: .compact, dropTarget: false, hoverBounce: true, suppressUntilExit: false))
        assert(!CompactBounce.isBounced(inside: true, presentation: .full, dropTarget: false, hoverBounce: true, suppressUntilExit: false))
        assert(!CompactBounce.isBounced(inside: true, presentation: .compact, dropTarget: true, hoverBounce: true, suppressUntilExit: false))
        assert(!CompactBounce.isBounced(inside: true, presentation: .compact, dropTarget: false, hoverBounce: true, suppressUntilExit: true),
               "After collapsing in place, the notch stays un-bounced until the pointer leaves")
        assert(CompactBounce.size(restingWidth: 192, topInset: 32, bounced: false) == CGSize(width: 192, height: 32))
        assert(CompactBounce.size(restingWidth: 192, topInset: 32, bounced: true) == CGSize(width: 192 + CompactBounce.widthDelta, height: 32 + CompactBounce.heightDelta))

        let now = Date(timeIntervalSince1970: 1000)
        var session = FocusSession()
        session.reset(minutes: 5)
        session.toggle(now: now)
        assert(session.running && session.remaining == 300)
        assert(!session.tick(now: now.addingTimeInterval(10.2)))
        assert(session.remaining == 290)
        session.toggle(now: now.addingTimeInterval(20))
        assert(!session.running && session.remaining == 280)
        session.toggle(now: now.addingTimeInterval(40))
        assert(session.deadline == now.addingTimeInterval(320))
        let saved = try JSONEncoder().encode(session)
        var restored = try JSONDecoder().decode(FocusSession.self, from: saved)
        assert(restored.tick(now: now.addingTimeInterval(400))) // sleep/relaunch past deadline
        assert(restored.remaining == 0 && !restored.running)
        assert(!restored.tick(now: now.addingTimeInterval(401))) // complete only once
        restored.toggle(now: now)
        assert(restored.remaining == 300)
        restored.reset(minutes: 50)
        assert(restored.progress == 1 && !restored.running)
        let separator = MediaSnapshot.separator
        let playingFields = ["Song\nWith a newline", "Artist", "Album", "playing", "TRACK-1"]
        let snapshot = MediaSnapshot(playingFields.joined(separator: separator))!
        assert(snapshot.title == "Song\nWith a newline" && snapshot.playing)
        let pausedFields = [playingFields[0], "Artist", "Album", "paused", "TRACK-1"]
        assert(MediaSnapshot(pausedFields.joined(separator: separator))!.key == snapshot.key)
        let changedAlbum = [playingFields[0], "Artist", "Different Album", "playing", "TRACK-1"]
        assert(MediaSnapshot(changedAlbum.joined(separator: separator))!.key != snapshot.key)
        assert(snapshot.artworkMismatchCondition == #"(persistent ID of currentItem as text) is not "TRACK-1""#,
               "Artwork lookup checks persistent ID when the track has one")
        let idlessSnapshot = MediaSnapshot(["Song", "Artist", "", "playing", ""].joined(separator: separator))!
        assert(idlessSnapshot.artworkMismatchCondition == #"name of currentItem is not "Song" or artist of currentItem is not "Artist" or album of currentItem is not """#,
               "Artwork lookup falls back to title/artist/album only when persistent ID is empty")
        assert(MediaSnapshot("stopped") == nil)
        assert(MediaSnapshot(["", "", "", "playing", ""].joined(separator: separator)) == nil)
        let timing = PlaybackTiming(duration: "200,5", position: "100", shuffle: "true", repeatMode: "one")
        assert(timing.duration == 200.5 && timing.shuffle == true && timing.repeatMode == "one")
        assert(timing.position(at: timing.sampledAt.addingTimeInterval(5), playing: true) == 105)
        assert(timing.position(at: timing.sampledAt.addingTimeInterval(5), playing: false) == 100)
        assert(timing.position(at: timing.sampledAt.addingTimeInterval(999), playing: true) == 200.5)
        let unavailable = PlaybackTiming(duration: "nan", position: "infinity", shuffle: "", repeatMode: "missing value")
        assert(unavailable.duration == 0 && !unavailable.hasPosition && unavailable.shuffle == nil && unavailable.repeatMode == nil)
        let richer = MediaSnapshot((playingFields + ["200", "10", "false", "all"]).joined(separator: separator))!
        assert(richer.key == snapshot.key && richer.playback.duration == 200)
        assert(PlaybackTiming.clock(3661) == "1:01:01" && PlaybackTiming.clock(-3) == "0:00")
        let urls = (0..<4).map { URL(fileURLWithPath: "/tmp/test-\($0)") }
        assert(ShelfSelection.select(urls[2], files: urls, selected: [urls[0]], anchor: urls[0], extend: true, toggle: false) == Set(urls[0...2]))
        assert(ShelfSelection.select(urls[2], files: urls, selected: [urls[0]], anchor: urls[0], extend: false, toggle: true) == [urls[0], urls[2]])
        assert(ShelfSelection.select(urls[0], files: urls, selected: [urls[0], urls[2]], anchor: urls[0], extend: false, toggle: true) == [urls[2]])
        print("PASS: playback timing, invalid metadata, elapsed bounds and shelf range/multiple selection")
        let favoriteFields = playingFields + ["200", "10", "false", "off"]
        assert(MediaSnapshot((favoriteFields + ["true"]).joined(separator: separator))?.favorite == true)
        assert(MediaSnapshot((favoriteFields + ["false"]).joined(separator: separator))?.favorite == false)
        assert(MediaSnapshot((favoriteFields + [""]).joined(separator: separator))?.favorite == nil)
        assert(snapshot.favorite == nil)
        print("PASS: favourite state parsing and unsupported-player fallback")
        var gesture = MusicGesture()
        func gestureEvent(_ dx: Double, _ dy: Double, _ now: Double, began: Bool = false, ended: Bool = false, momentum: Bool = false, volume: Bool = true, tracks: Bool = true, reverseV: Bool = false, reverseT: Bool = false) -> MusicGesture.Action? {
            gesture.consume(dx: dx, dy: dy, began: began, ended: ended, momentum: momentum, now: now, sensitivity: 1, volumeEnabled: volume, tracksEnabled: tracks, reverseVolume: reverseV, reverseTracks: reverseT)
        }
        assert(gestureEvent(4, 3, 0, began: true) == nil) // diagonal noise
        assert(gestureEvent(70, 1, 0.01) == .next)
        assert(gestureEvent(90, 0, 0.02) == nil) // one skip per swipe
        assert(gestureEvent(90, 0, 0.4, momentum: true) == nil) // inertia never skips
        assert(gestureEvent(-70, 0, 1, began: true) == .previous)
        assert(gestureEvent(70, 0, 2, began: true, reverseT: true) == .previous)
        assert(gestureEvent(70, 0, 3, began: true, tracks: false) == nil)
        if case .volume(let delta) = gestureEvent(0, 10, 4, began: true) { assert(abs(delta - 1.8) < 0.00001) } else { assertionFailure("Expected volume adjustment") }
        assert(gestureEvent(0, 10, 4.01, momentum: true) == nil)
        assert(gestureEvent(0, 10, 5, began: true, volume: false) == nil)
        if case .volume(let delta) = gestureEvent(0, 10, 6, began: true, reverseV: true) { assert(abs(delta + 1.8) < 0.00001) } else { assertionFailure("Expected reversed volume") }
        assert(gestureEvent(80, 0, 6.01) == nil) // locked vertical axis cannot become track skip
        _ = gestureEvent(0, 0, 6.02, ended: true)
        assert(gestureEvent(70, 0, 6.03, began: true) == .next)
        print("PASS: gesture thresholds, axis lock, one skip per swipe, momentum rejection, direction and disabled controls")
        // Login item: the agent must describe this copy of the app, and a moved app invalidates it.
        let spec = LoginItemSpec.plist(executable: "/tmp/Island.app/Contents/MacOS/Island")
        assert(spec["Label"] as? String == "local.island.desktop.login")
        assert(spec["ProgramArguments"] as? [String] == ["/tmp/Island.app/Contents/MacOS/Island"], "launchd starts the binary")
        assert(spec["RunAtLoad"] as? Bool == true && spec["KeepAlive"] as? Bool == false, "opens at login, no respawn loop")
        assert(LoginItemSpec.matches(spec, executable: "/tmp/Island.app/Contents/MacOS/Island"))
        assert(!LoginItemSpec.matches(spec, executable: "/Applications/Island.app/Contents/MacOS/Island"), "a moved app leaves a stale agent")
        assert(!LoginItemSpec.matches(["Label": "other"], executable: "/tmp/Island.app/Contents/MacOS/Island"))
        var relaunched = spec; relaunched["RunAtLoad"] = false
        assert(!LoginItemSpec.matches(relaunched, executable: "/tmp/Island.app/Contents/MacOS/Island"))
        print("PASS: login item agent shape, path matching and stale detection")
        // Accessibility hint: a rebuild changes the hash, so trust must not read as "never asked".
        assert(HUDGrantHint.state(trusted: true, grantedBefore: false) == .granted)
        assert(HUDGrantHint.state(trusted: true, grantedBefore: true) == .granted, "still granted stays granted")
        assert(HUDGrantHint.state(trusted: false, grantedBefore: true) == .lostAfterRebuild)
        assert(HUDGrantHint.state(trusted: false, grantedBefore: false) == .neverGranted)
        print("PASS: HUD grant hint distinguishes never-granted from lost-after-rebuild")
        // Battery HUDs are edge-triggered, warn once per discharge cycle, and reset on charge.
        var batteryWatch = BatteryWatch()
        assert(batteryWatch.update(battery: 50, charging: false, hadBattery: true, wasCharging: false).isEmpty)
        assert(batteryWatch.update(battery: 20, charging: false, hadBattery: true, wasCharging: false) == [.low(20)])
        assert(batteryWatch.update(battery: 19, charging: false, hadBattery: true, wasCharging: false).isEmpty)
        assert(batteryWatch.update(battery: 10, charging: false, hadBattery: true, wasCharging: false) == [.low(10)])
        assert(batteryWatch.update(battery: 9, charging: false, hadBattery: true, wasCharging: false).isEmpty)
        assert(batteryWatch.update(battery: 9, charging: true, hadBattery: true, wasCharging: false) == [.power(9, charging: true)])
        assert(!batteryWatch.lowNotified && !batteryWatch.criticalNotified, "Charging resets the warning ladder")
        assert(batteryWatch.update(battery: 9, charging: false, hadBattery: true, wasCharging: true) == [.power(9, charging: false)])
        assert(batteryWatch.update(battery: 9, charging: false, hadBattery: true, wasCharging: false) == [.low(9)])
        assert(batteryWatch.update(battery: 5, charging: false, hadBattery: false, wasCharging: false).isEmpty, "Desktops never warn")
        print("PASS: battery power transitions, one low warning, critical warning, reset on charge")
        // Bluetooth devices come from system_profiler JSON, so no Bluetooth permission is needed.
        let bluetoothJSON = """
        {"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro":{"device_address":"AA:BB","device_batteryLevelLeft":"77%","device_minorType":"Headset"}},{"Keyboard":{"device_address":"CC:DD","device_minorType":"Keyboard"}}],"device_not_connected":[{"WH-1000XM5":{"device_address":"EE:FF"}}]}]}
        """
        let bluetoothDevices = BluetoothPlanner.connected(fromJSON: Data(bluetoothJSON.utf8))!
        assert(bluetoothDevices.count == 2)
        let airpods = bluetoothDevices.first { $0.name == "AirPods Pro" }!
        assert(airpods.id == "AA:BB" && airpods.battery == "77%" && airpods.detail == "Connected · 77%")
        assert(airpods.symbol == "airpodspro")
        assert(bluetoothDevices.first { $0.name == "Keyboard" }?.symbol == "keyboard")
        assert(BluetoothPlanner.connected(fromJSON: Data("{}".utf8)) == nil)
        assert(BluetoothPlanner.connected(fromJSON: Data("{\"SPBluetoothDataType\":[]}".utf8)) == [])
        let previousDevices = Dictionary(uniqueKeysWithValues: bluetoothDevices.map { ($0.id, $0) })
        let replacement = BluetoothDevice(id: "GG:HH", name: "MX Master", minorType: "Mouse", battery: nil)
        let changes = BluetoothPlanner.changes(previous: previousDevices, current: [replacement])
        assert(changes.contains(.connected(replacement)))
        assert(changes.contains(.disconnected(airpods)))
        assert(changes.count == 3)

        // Split AirPods battery (L, R, Case) parsing and breakdown
        let airpodsSplitJSON = """
        {"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro 2":{"device_address":"11:22","device_batteryLevelLeft":"80%","device_batteryLevelRight":"70%","device_batteryLevelCase":"50%","device_minorType":"Headphones"}}]}]}
        """
        let splitDevices = BluetoothPlanner.connected(fromJSON: Data(airpodsSplitJSON.utf8))!
        let splitAirPods = splitDevices.first!
        assert(splitAirPods.battery == "L 80% · R 70%")
        assert(splitAirPods.batteryLeft == "80%")
        assert(splitAirPods.batteryRight == "70%")
        assert(splitAirPods.batteryCase == "50%")
        assert(splitAirPods.breakdown == "L: 80% · R: 70% · Case: 50%")

        let airpodsEqualJSON = """
        {"SPBluetoothDataType":[{"device_connected":[{"AirPods":{"device_address":"33:44","device_batteryLevelLeft":"90%","device_batteryLevelRight":"90%","device_batteryLevelCase":"100%","device_minorType":"Headphones"}}],"device_not_connected":[{"XN🦄":{"device_address":"55:66","device_batteryLevelLeft":"80%","device_batteryLevelRight":"80%","device_batteryLevelCase":"53%","device_minorType":"Headphones"}},{"WH-1000XM5":{"device_address":"77:88","device_minorType":"Headset"}}]}]}
        """
        let equalDevices = BluetoothPlanner.connected(fromJSON: Data(airpodsEqualJSON.utf8))!
        let equalAirPods = equalDevices.first!
        assert(equalAirPods.battery == "90%" && equalAirPods.isConnected)
        assert(equalAirPods.breakdown == "Pods: 90% · Case: 100%")
        let allBluetooth = BluetoothPlanner.allDevices(fromJSON: Data(airpodsEqualJSON.utf8))!
        assert(allBluetooth.count == 2, "Includes connected devices plus nearby battery-reporting devices")
        let nearbyPods = allBluetooth.first { $0.name == "XN🦄" }!
        assert(!nearbyPods.isConnected && nearbyPods.battery == "80%" && nearbyPods.breakdown == "Pods: 80% · Case: 53%" && nearbyPods.symbol == "airpodspro")

        // System telemetry
        let telemetry = SystemTelemetry()
        telemetry.refreshCPU()
        telemetry.refreshCPU()
        assert(telemetry.cpuPercent >= 0 && telemetry.cpuPercent <= 100)
        assert(telemetry.gpuPercent >= 0 && telemetry.gpuPercent <= 100)
        assert(telemetry.memoryPercent > 0 && telemetry.memoryPercent <= 100)
        assert(!telemetry.memorySummary.isEmpty)
        assert(telemetry.fanRPM >= 0)
        assert(telemetry.fanPercent >= 0 && telemetry.fanPercent <= 100)

        // Media enhancements: Lyrics & Queue
        let sampleLRC = """
        [00:01.00] First line
        [00:03.00]   
        [00:04.50] Second line
        [00:10.25] Third line
        """
        let parsedLRC = LyricsParser.parse(sampleLRC)
        assert(parsedLRC.count == 3, "Empty timestamp lines are skipped")
        assert(parsedLRC[0].text == "First line" && parsedLRC[0].isSynced)
        assert(abs(parsedLRC[0].time - 1.0) < 0.01)
        assert(parsedLRC[1].text == "Second line" && parsedLRC[1].isSynced)
        assert(abs(parsedLRC[1].time - 4.5) < 0.01)
        assert(parsedLRC[2].text == "Third line" && parsedLRC[2].isSynced)
        assert(abs(parsedLRC[2].time - 10.25) < 0.01)

        let plainLyrics = """
        Plain line one
        Plain line two
        """
        let parsedPlain = LyricsParser.parse(plainLyrics)
        assert(parsedPlain.count == 2)
        assert(parsedPlain[0].text == "Plain line one" && parsedPlain[0].time == 0.0 && !parsedPlain[0].isSynced)
        assert(parsedPlain[1].text == "Plain line two" && parsedPlain[1].time == 1.0 && !parsedPlain[1].isSynced)

        assert(LyricsParser.cleanSearchTerm("Chandelier (Official Video)") == "Chandelier")
        assert(LyricsParser.cleanSearchTerm("Sia - Topic") == "Sia")

        assert(LyricsParser.parse("   \n\n  ").isEmpty)

        let queueTrack = MediaQueueTrack(id: "1", title: "Song A", artist: "Artist B", offset: 2)
        assert(queueTrack.title == "Song A" && queueTrack.offset == 2)
        assert(MediaSubmode.standard.rawValue == "standard")
        assert(MediaSubmode.queue.rawValue == "queue")
        assert(MediaSubmode.lyrics.rawValue == "lyrics")

        print("PASS: Bluetooth JSON parsing, device symbols, battery text, connect and disconnect diffs")
        // Calendar: the list is chronological, all-day events never count down, and only one
        // alert fires per event inside the five-minute lead window.
        let calendarNow = Date(timeIntervalSince1970: 1_700_000_000)
        func event(_ id: String, _ offset: TimeInterval, _ duration: TimeInterval = 1800,
                   allDay: Bool = false) -> CalendarEventSnapshot {
            CalendarEventSnapshot(id: id, title: id, start: calendarNow.addingTimeInterval(offset),
                                  end: calendarNow.addingTimeInterval(offset + duration), allDay: allDay,
                                  calendarName: "Work", colorHex: "#FF0000")
        }
        let midnight = Calendar.current.startOfDay(for: calendarNow)
        let allDay = CalendarEventSnapshot(id: "holiday", title: "Holiday", start: midnight,
                                           end: midnight.addingTimeInterval(86_400), allDay: true)
        let running = event("running", -600, 3600)
        let soon = event("soon", 12 * 60)
        let later = event("later", 3 * 3600)
        let past = event("past", -7200)
        let list = CalendarPlanner.upcoming([later, past, soon, running, allDay], now: calendarNow)
        assert(list.map(\.id) == ["running", "soon", "later"], "Chronological, capped at three, past events removed")
        assert(CalendarPlanner.upcoming([allDay, later], now: calendarNow).map(\.id) == ["later", "holiday"],
               "All-day entries fill a row when there is room")
        assert(CalendarPlanner.focused([allDay, later, soon], now: calendarNow)?.id == "soon", "All-day and far events do not drive the notch")
        assert(CalendarPlanner.focused([running, soon], now: calendarNow)?.id == "running", "An event in progress is current")
        assert(CalendarPlanner.compactBadge(for: soon, now: calendarNow) == "12m")
        assert(CalendarPlanner.compactBadge(for: running, now: calendarNow) == "now")
        assert(CalendarPlanner.compactBadge(for: later, now: calendarNow) == nil)
        assert(CalendarPlanner.compactBadge(for: allDay, now: calendarNow) == nil)
        assert(CalendarPlanner.relativeLabel(for: soon, now: calendarNow) == "in 12m")
        assert(CalendarPlanner.relativeLabel(for: running, now: calendarNow) == "now")
        let imminent = event("imminent", 4 * 60)
        assert(CalendarPlanner.alert([imminent], now: calendarNow, alerted: [])?.id == "imminent")
        assert(CalendarPlanner.alert([imminent], now: calendarNow, alerted: ["imminent"]) == nil, "An event alerts once")
        assert(CalendarPlanner.alert([soon], now: calendarNow, alerted: []) == nil, "Outside the ten-minute lead window")
        assert(CalendarPlanner.alert([allDay, imminent], now: calendarNow, alerted: [])?.id == "imminent")
        let tenMinute = event("ten", 9 * 60)
        assert(CalendarPlanner.alert([tenMinute], now: calendarNow, alerted: [])?.id == "ten", "Nine minutes is inside the lead")
        assert(CalendarPlanner.alert([event("eleven", 11 * 60)], now: calendarNow, alerted: []) == nil)
        assert(CalendarPlanner.alert([soon], now: calendarNow, alerted: [], lead: 15 * 60)?.id == "soon",
               "A longer lead catches the same event")
        assert(CalendarPlanner.alert([imminent], now: calendarNow, alerted: [], lead: 2 * 60) == nil,
               "A shorter lead leaves it alone")
        assert(CalendarPlanner.focusWindow == 3600 && CalendarPlanner.alertLead == 600)
        // Calendar's URL scheme: item identifier alone for one-offs, UTC occurrence prefix for recurring.
        let oneOff = CalendarEventSnapshot(id: "one", title: "One", start: Date(timeIntervalSince1970: 0),
                                            end: Date(timeIntervalSince1970: 3600),
                                            calendarItemIdentifier: "ABC:123")
        assert(CalendarLinker.url(for: oneOff)?.absoluteString.hasPrefix("ical://ekevent/") == true)
        assert(CalendarLinker.url(for: oneOff)?.absoluteString.contains("ABC") == true)
        assert(CalendarLinker.url(for: oneOff)?.absoluteString.contains("19700101T000000Z") == false)
        let recurring = CalendarEventSnapshot(id: "rec", title: "Recurring", start: Date(timeIntervalSince1970: 0),
                                               end: Date(timeIntervalSince1970: 3600),
                                               calendarItemIdentifier: "ABC:123", recurring: true)
        assert(CalendarLinker.url(for: recurring)?.absoluteString.contains("19700101T000000Z") == true)
        assert(CalendarLinker.url(for: CalendarEventSnapshot(id: "empty", title: "Empty",
                                                              start: Date(), end: Date())) == nil)
        assert(CalendarPlanner.compactBadge(for: event("near", 59 * 60), now: calendarNow) == "59m")
        assert(CalendarPlanner.compactBadge(for: event("boundary", 60 * 60), now: calendarNow) == "1h")
        assert(CalendarPlanner.compactBadge(for: event("far", 90 * 60), now: calendarNow) == nil)
        let duplicateA = CalendarEventSnapshot(id: "dup-a", title: "Design review",
                                               start: calendarNow.addingTimeInterval(600),
                                               end: calendarNow.addingTimeInterval(2400),
                                               calendarName: "Work", calendarID: "work")
        let duplicateB = CalendarEventSnapshot(id: "dup-b", title: "Design review",
                                               start: calendarNow.addingTimeInterval(600),
                                               end: calendarNow.addingTimeInterval(2400),
                                               location: "Zoom", calendarName: "Personal", calendarID: "personal",
                                               url: URL(string: "https://zoom.us/j/123"))
        let deduped = CalendarPlanner.deduplicated([duplicateA, duplicateB])
        assert(deduped.count == 1 && deduped[0].id == "dup-b", "Duplicate invite keeps the copy with a meeting link")
        assert(CalendarPlanner.deduplicated([duplicateA, event("different", 12 * 60)]).count == 2)
        // Meeting links come from the structured URL or a link written into the location field.
        let zoomURL = URL(string: "https://zoom.us/j/123")!
        let zoomEvent = CalendarEventSnapshot(id: "zoom", title: "Standup",
                                              start: calendarNow.addingTimeInterval(10 * 60),
                                              end: calendarNow.addingTimeInterval(40 * 60),
                                              url: zoomURL)
        assert(CalendarPlanner.meetingURL(for: zoomEvent) == zoomURL)
        assert(CalendarPlanner.isJoinable(zoomEvent, now: calendarNow))
        assert(!CalendarPlanner.isJoinable(zoomEvent, now: calendarNow.addingTimeInterval(60 * 60)))
        let locationEvent = CalendarEventSnapshot(id: "location-link", title: "Lecture",
                                                  start: calendarNow.addingTimeInterval(5 * 60),
                                                  end: calendarNow.addingTimeInterval(65 * 60),
                                                  location: "Join at https://meet.google.com/abc-defg-hij.")
        assert(CalendarPlanner.meetingURL(for: locationEvent)?.absoluteString == "https://meet.google.com/abc-defg-hij")
        let fileEvent = CalendarEventSnapshot(id: "file", title: "Local",
                                              start: calendarNow.addingTimeInterval(5 * 60),
                                              end: calendarNow.addingTimeInterval(35 * 60),
                                              url: URL(fileURLWithPath: "/tmp/meeting"))
        assert(CalendarPlanner.meetingURL(for: fileEvent) == nil)
        let allDayLink = CalendarEventSnapshot(id: "all-day-link", title: "Conference day",
                                               start: midnight, end: midnight.addingTimeInterval(86_400),
                                               allDay: true, location: "https://zoom.us/j/1")
        assert(!CalendarPlanner.isJoinable(allDayLink, now: calendarNow), "All-day entries never turn into Join buttons")
        assert(CalendarPlanner.meetingURL(for: event("plain", 10 * 60)) == nil)
        assert(CalendarPlanner.detail(for: running, now: calendarNow).contains("Until"))
        assert(IslandTab.defaultOrder == [0, 1, 7, 8, 9, 10, 11, 4, 5, 6, 2],
               "Mixer, Clipboard, Downloads, Shots and System sit beside Music, Tasks near Weather")
        assert(IslandTab(rawValue: 5)?.title == "Weather" && IslandTab(rawValue: 5)?.icon == "cloud.sun.fill")
        assert(IslandTab(rawValue: 6)?.title == "Tasks" && IslandTab(rawValue: 6)?.icon == "checklist")
        assert(IslandTab(rawValue: 4)?.title == "Calendar" && IslandTab(rawValue: 3) == nil,
               "Raw 3 is retired with the Space tab and must never be reused")
        assert(IslandTab(rawValue: 7)?.title == "Mixer" && IslandTab(rawValue: 7)?.icon == "speaker.wave.2.fill")
        assert(IslandTab(rawValue: 8)?.title == "Clipboard" && IslandTab(rawValue: 8)?.icon == "doc.on.clipboard.fill")
        assert(IslandTab(rawValue: 9)?.title == "Downloads" && IslandTab(rawValue: 9)?.icon == "arrow.down.circle.fill")
        assert(IslandTab(rawValue: 10)?.title == "Shots" && IslandTab(rawValue: 10)?.icon == "camera.viewfinder",
               "Screenshots is raw 10 and says Shots in the strip")
        assert(IslandTab(rawValue: 11)?.title == "System" && IslandTab(rawValue: 11)?.icon == "cpu",
               "System is raw 11")
        assert(IslandTab(rawValue: 3) == nil, "Raw 3 stays retired even after more tabs")
        assert(IslandTab.all.count == 11, "Eleven sections, no duplicates")
        // Per-app volume: full is untouched by design, and the slider curve is monotonic.
        assert(!MixerVolume.wantsTap(percent: 100), "An app at full is never tapped")
        assert(MixerVolume.wantsTap(percent: 99) && MixerVolume.wantsTap(percent: 0))
        assert(MixerVolume.amplitude(percent: 100) == 1)
        assert(MixerVolume.amplitude(percent: 0) == 0)
        assert(abs(MixerVolume.amplitude(percent: 50) - 0.25) < 0.0001, "Half the slider is a quarter of the amplitude")
        var previous = -1.0
        for step in stride(from: 0.0, through: 100.0, by: 5.0) {
            let value = MixerVolume.amplitude(percent: step)
            assert(value >= previous, "The curve never goes backwards")
            previous = value
        }
        assert(MixerVolume.amplitude(percent: 140) == 1 && MixerVolume.amplitude(percent: -20) == 0)
        print("PASS: mixer tab identity, full stays untouched, gain curve monotonic and clamped")
        // Weather: real Open-Meteo shapes, unit conversion, current-hour filtering and labels.
        let weather = WeatherSnapshot(
            city: "Singapore", timezone: "Asia/Singapore",
            current: .init(time: "2026-11-02T16:45", temperature: 30.3, apparent: 35.6,
                           humidity: 66, code: 1, isDay: true, wind: 1.9),
            hourly: [
                .init(time: "2026-11-02T15:00", temperature: 30, code: 1, precipitation: 10, isDay: true),
                .init(time: "2026-11-02T16:00", temperature: 31, code: 2, precipitation: 20, isDay: true),
                .init(time: "2026-11-02T17:00", temperature: 30, code: 61, precipitation: 60, isDay: true),
                .init(time: "2026-11-02T18:00", temperature: 29, code: 3, precipitation: 30, isDay: false),
                .init(time: "2026-11-02T19:00", temperature: 28, code: 0, precipitation: 0, isDay: false)
            ],
            daily: [
                .init(date: "2026-11-02", code: 2, high: 31, low: 25, precipitation: 40),
                .init(date: "2026-11-03", code: 61, high: 30, low: 24, precipitation: 80),
                .init(date: "2026-11-04", code: 0, high: 32, low: 25, precipitation: 0)
            ],
            fetchedAt: Date(timeIntervalSince1970: 0))
        assert(WeatherPlanner.nextHours(weather).map(\.time) ==
               ["2026-11-02T16:00", "2026-11-02T17:00", "2026-11-02T18:00", "2026-11-02T19:00"],
               "Hourly starts at the current hour, not midnight")
        assert(WeatherPlanner.nextDays(weather).count == 3)
        assert(WeatherPlanner.temperature(30, unit: .celsius) == "30°")
        assert(WeatherPlanner.temperature(30, unit: .fahrenheit) == "86°")
        assert(WeatherPlanner.temperature(-5, unit: .fahrenheit) == "23°")
        assert(WeatherPlanner.highLow(weather.daily[0], unit: .celsius) == "31° / 25°")
        assert(WeatherPlanner.hourLabel("2026-11-02T16:00") == "16:00")
        assert(WeatherPlanner.weekday("2026-11-02", timezone: "Asia/Singapore") == "Mon")
        assert(WeatherCode.condition(61) == "Rain" && WeatherCode.condition(95) == "Thunderstorm")
        assert(WeatherCode.symbol(0, isDay: true) == "sun.max.fill" && WeatherCode.symbol(0, isDay: false) == "moon.stars.fill")
        assert(WeatherCode.symbol(95, isDay: true) == "cloud.bolt.rain.fill")
        assert(WeatherCode.symbol(66, isDay: true) == "cloud.sleet.fill", "Freezing rain is sleet, not ordinary rain")
        assert(WeatherCode.symbol(80, isDay: true) == "cloud.sun.rain.fill" && WeatherCode.symbol(80, isDay: false) == "cloud.moon.rain.fill")
        assert(WeatherCode.symbol(82, isDay: true) == "cloud.heavyrain.fill")
        assert(WeatherCity.singapore.displayName == "Singapore")
        assert(WeatherPlanner.uvCategory(2.1) == "Low" && WeatherPlanner.uvCategory(4.5) == "Mod" && WeatherPlanner.uvCategory(7.2) == "High" && WeatherPlanner.uvCategory(9.0) == "V.High" && WeatherPlanner.uvCategory(11.5) == "Extreme")
        assert(WeatherPlanner.uvText(6.4) == "UV 6 High")
        assert(WeatherPlanner.sunTimeLabel("2026-11-02T06:51") == "06:51")
        let nextSet = WeatherPlanner.nextSunEvent(currentISO: "2026-11-02T14:20", sunriseISO: "2026-11-02T06:51", sunsetISO: "2026-11-02T18:54")
        assert(nextSet?.symbol == "sunset.fill" && nextSet?.time == "18:54")
        let nextRise = WeatherPlanner.nextSunEvent(currentISO: "2026-11-02T05:30", sunriseISO: "2026-11-02T06:51", sunsetISO: "2026-11-02T18:54")
        assert(nextRise?.symbol == "sunrise.fill" && nextRise?.time == "06:51")
        print("PASS: weather units, WMO icons/conditions, current-hour filtering and weekday labels")
        // Reminders: overdue first, dated before undated, completed hidden, human due labels.
        var noonComponents = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        noonComponents.hour = 12
        let noon = Calendar.current.date(from: noonComponents)!
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: noon)!
        let reminders = [
            ReminderSnapshot(id: "undated", title: "Anytime task"),
            ReminderSnapshot(id: "later", title: "Later", due: noon.addingTimeInterval(3 * 86_400)),
            ReminderSnapshot(id: "today", title: "Today", due: noon.addingTimeInterval(3600), hasTime: true),
            ReminderSnapshot(id: "overdue", title: "Overdue", due: noon.addingTimeInterval(-3600), hasTime: true),
            ReminderSnapshot(id: "done", title: "Done", due: noon, completed: true)
        ]
        assert(ReminderPlanner.upcoming(reminders, now: noon, limit: 3).map(\.id) == ["overdue", "today", "later"],
               "Overdue and dated reminders come first; completed tasks stay hidden")
        assert(ReminderPlanner.upcoming(reminders, now: noon, limit: 4).last?.id == "undated")
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: noon)!
        let olderOverdue = ReminderSnapshot(id: "older", title: "Older", due: yesterday)
        let todayOnly = ReminderSnapshot(id: "todayOnly", title: "Today task", due: noon.addingTimeInterval(3600), hasTime: true)
        assert(ReminderPlanner.upcoming([olderOverdue, todayOnly], now: noon, limit: 2).first?.id == "todayOnly",
               "Today's task outranks an older overdue task")
        assert(ReminderPlanner.todayCount([olderOverdue, todayOnly], now: noon) == 1)
        assert(ReminderPlanner.headerLabel([olderOverdue, todayOnly], now: noon) == "1 TODAY · 1 OVERDUE")
        assert(ReminderPlanner.overdueCount(reminders, now: noon) == 1)
        assert(ReminderPlanner.dueLabel(for: reminders[3], now: noon) == "Overdue")
        assert(ReminderPlanner.dueLabel(for: ReminderSnapshot(id: "allDayToday", title: "All day", due: noon), now: noon) == "Today",
               "A date with no time is due all day, so noon has not made it overdue")
        assert(ReminderPlanner.dueLabel(for: reminders[2], now: noon).hasPrefix("Today"))
        assert(ReminderPlanner.dueLabel(for: ReminderSnapshot(id: "tomorrow", title: "Tomorrow", due: tomorrow), now: noon) == "Tomorrow")
        assert(ReminderPlanner.dueLabel(for: reminders[0], now: noon) == "Anytime")
        assert(ReminderSnapshot(id: "blank", title: "  ").displayTitle == "Untitled reminder")

        // Corner controls: four circles beside the island, one per corner, never
        // overlapping the black shape. The window grows by one gutter a side.
        let islandWidth: CGFloat = 480
        let topInset: CGFloat = 34
        let stage = CGSize(width: CornerLayout.stageWidth(islandWidth: islandWidth),
                           height: topInset + 240)
        assert(CornerLayout.gutter == 64, "A 44pt circle, a 12pt gap and an 8pt margin")
        assert(stage.width == islandWidth + 128)
        assert(CornerLayout.center(.topLeading, stage: stage, topInset: topInset) == CGPoint(x: 30, y: 68))
        assert(CornerLayout.center(.topTrailing, stage: stage, topInset: topInset) == CGPoint(x: stage.width - 30, y: 68))
        assert(CornerLayout.center(.bottomLeading, stage: stage, topInset: topInset) == CGPoint(x: 30, y: 240))
        assert(CornerLayout.center(.bottomTrailing, stage: stage, topInset: topInset) == CGPoint(x: stage.width - 30, y: 240))
        // The mixer circle sits under the pin, splitting the trailing edge into even gaps.
        let middle = CornerLayout.center(.middleTrailing, stage: stage, topInset: topInset)
        assert(middle == CGPoint(x: stage.width - 30, y: 154), "Trailing middle is midway between the pin and Settings")
        assert(middle.y - 68 == 240 - middle.y, "Equal gaps above and below")
        assert(CornerSlot.allCases.count == 5)
        assert(CornerLayout.slot(at: middle, stage: stage, topInset: topInset) == .middleTrailing,
               "The mixer circle is hittable where it is drawn")
        for inset in [CGFloat(0), 34] {
            let trailing = [CornerSlot.topTrailing, .middleTrailing, .bottomTrailing]
                .map { CornerLayout.rect($0, stage: stage, topInset: inset) }
            assert(trailing[0].maxY < trailing[1].minY && trailing[1].maxY < trailing[2].minY,
                   "The three trailing circles never overlap at inset \(inset)")
        }
        assert(CornerLayout.clear(ofIslandAt: stage), "Every circle clears the island and its gap")
        assert(CornerLayout.islandRect(stage: stage, topInset: topInset) == CGRect(x: 64, y: 0, width: 480, height: 274))
        assert(CornerLayout.slot(at: CGPoint(x: 30, y: 68), stage: stage, topInset: topInset) == .topLeading)
        assert(CornerLayout.slot(at: CGPoint(x: 30, y: 240), stage: stage, topInset: topInset) == .bottomLeading)
        assert(CornerLayout.slot(at: CGPoint(x: 300, y: 120), stage: stage, topInset: topInset) == nil, "The island is not a corner")
        assert(CornerLayout.slot(at: CGPoint(x: 30, y: 150), stage: stage, topInset: topInset) == nil, "Between two circles is not a hit")
        assert(CornerLayout.hit(CGPoint(x: 300, y: 120), stage: stage, topInset: topInset))
        assert(!CornerLayout.hit(CGPoint(x: 20, y: 150), stage: stage, topInset: topInset), "The transparent gutter passes clicks through")
        assert(CornerAction.action(for: .topLeading) == .sections)
        assert(CornerAction.action(for: .topTrailing) == .pin)
        assert(CornerAction.action(for: .bottomLeading) == .collapse)
        assert(CornerAction.action(for: .bottomTrailing) == .settings)
        assert(CornerAction.action(for: .middleTrailing) == .mixer)
        // The bottom-left circle is the configurable one: collapse until a real
        // section is chosen, and never a shortcut to something that no longer exists.
        assert(CornerAction.action(for: .bottomLeading, shortcutTab: nil) == .collapse)
        assert(CornerAction.action(for: .bottomLeading, shortcutTab: -1) == .collapse, "−1 is collapse")
        assert(CornerAction.action(for: .bottomLeading, shortcutTab: IslandTab.clipboard.rawValue) == .shortcut)
        assert(CornerAction.action(for: .bottomLeading, shortcutTab: 3) == .collapse,
               "A retired raw value cannot become a shortcut")
        assert(CornerAction.action(for: .bottomLeading, shortcutTab: 99) == .collapse)
        assert(CornerAction.action(for: .topLeading, shortcutTab: 8) == .sections,
               "The other circles ignore the shortcut preference")
        assert(Set(CornerAction.allCases.map(\.symbol)).count == CornerAction.allCases.count)
        // The wheel belongs to the section it is over: the mixer trims a row,
        // the music section is the only one allowed to touch the master volume.
        assert(PanelScroll.takesVolume(tab: IslandTab.music.rawValue))
        assert(!PanelScroll.takesVolume(tab: IslandTab.mixer.rawValue))
        assert(!PanelScroll.takesVolume(tab: IslandTab.clipboard.rawValue))
        assert(!PanelScroll.takesVolume(tab: IslandTab.calendar.rawValue))
        assert(PanelScroll.mixerStep(precise: false, delta: 1) == 2, "One notch is two points")
        assert(PanelScroll.mixerStep(precise: false, delta: -1) == -2, "Scrolling down trims")
        assert(PanelScroll.mixerStep(precise: false, delta: 40) == 4, "A violent flick is clamped")
        assert(PanelScroll.mixerStep(precise: true, delta: 10) == 3.5, "A trackpad tick is finer")
        assert(PanelScroll.mixerStep(precise: true, delta: -60) == -4, "…and clamped the same way")
        // No row under the pointer means the list keeps the scroll.
        assert(PanelScroll.mixerAdjustment(hovered: nil, precise: false, delta: 2) == nil)
        assert(PanelScroll.mixerAdjustment(hovered: "x", precise: false, delta: 0) == nil, "A zero scroll is nothing")
        let adjustment = PanelScroll.mixerAdjustment(hovered: "com.apple.Music", precise: false, delta: -1)
        assert(adjustment?.id == "com.apple.Music" && adjustment?.amount == -2,
               "A notch down trims that row by two points")
        print("PASS: corner control placement, hit testing, gutter pass-through and actions")
        print("PASS: the wheel trims the mixer row it is over and only music owns the master volume")
        // Reordering by dragging: the item lands where it was dropped, everything
        // else keeps its relative order, and a bad request is a no-op.
        assert(LayoutOrder.move([0, 1, 2], from: 0, to: 2) == [1, 2, 0], "Dragged down, it lands last")
        assert(LayoutOrder.move([0, 1, 2], from: 2, to: 0) == [2, 0, 1], "Dragged up, it lands first")
        assert(LayoutOrder.move([0, 1, 2], from: 1, to: 1) == [0, 1, 2], "Dropping on itself changes nothing")
        assert(LayoutOrder.move([0, 1, 2], from: -1, to: 0) == [0, 1, 2], "Off the start is ignored")
        assert(LayoutOrder.move([0, 1, 2], from: 0, to: 9) == [0, 1, 2], "Off the end is ignored")
        var order = IslandTab.defaultOrder
        for from in order.indices {
            for to in order.indices {
                let moved = LayoutOrder.move(order, from: from, to: to)
                assert(moved.count == order.count && Set(moved) == Set(order),
                       "A move is a permutation, from \(from) to \(to)")
            }
        }
        order = LayoutOrder.move(order, from: 0, to: order.count - 1)
        assert(order.last == IslandTab.defaultOrder.first, "…and the dragged tab really is at the drop point")
        // Onboarding: welcome once, What's New once per version, silence after.
        assert(OnboardingPlan.presentation(hasOnboarded: false, lastSeenVersion: "", currentVersion: "1.2.0") == .welcome,
               "A fresh install is welcomed")
        assert(OnboardingPlan.presentation(hasOnboarded: false, lastSeenVersion: "1.1.0", currentVersion: "1.2.0") == .welcome,
               "…even if a version was somehow recorded first")
        assert(OnboardingPlan.presentation(hasOnboarded: true, lastSeenVersion: "1.1.0", currentVersion: "1.2.0") == .whatsNew,
               "An update shows the notes once")
        assert(OnboardingPlan.presentation(hasOnboarded: true, lastSeenVersion: "1.2.0", currentVersion: "1.2.0") == .none,
               "A second launch of the same version shows nothing")
        assert(OnboardingPlan.next(0) == 1 && OnboardingPlan.next(OnboardingPlan.pageCount - 1) == OnboardingPlan.pageCount - 1,
               "Continue stops on the last page")
        assert(OnboardingPlan.previous(0) == 0 && OnboardingPlan.previous(2) == 1, "Back stops on the first")
        assert(OnboardingPlan.isLast(OnboardingPlan.pageCount - 1) && !OnboardingPlan.isLast(0))
        assert((0..<OnboardingPlan.pageCount).map(OnboardingPlan.title(for:)).allSatisfy { !$0.isEmpty })
        assert(!WhatsNew.notes.isEmpty, "The update window has something to say")
        print("PASS: drag-reorder moves a row to the drop point and never loses or duplicates one")
        // A click-opened panel is held only for its animation; a menu-opened one
        // keeps a floor so it cannot vanish before the pointer reaches it.
        assert(PanelHold.afterShow(grace: false, motion: 0.12) == 0.2, "A click waits for the animation, nothing more")
        assert(PanelHold.afterShow(grace: false, motion: 0) == 0.08)
        assert(PanelHold.afterShow(grace: true, motion: 0.12) == 2, "The menu path keeps its two-second floor")
        assert(PanelHold.afterShow(grace: true, motion: 1.0) == 2)
        assert(PanelHold.afterShow(grace: false, motion: 0.12) < PanelHold.afterShow(grace: true, motion: 0.12),
               "The closing delay is what you feel after a click, not a fixed hold")
        // HoverIntent deadline scheduling and dynamic global pointer monitor.
        var deadlineIntent = HoverIntent()
        assert(deadlineIntent.deadline(openDelay: 0.15, closeDelay: 0.35) == nil, "No pending hover intent means no timer wakeup")
        _ = deadlineIntent.action(inside: true, expanded: false, held: false, hoverEnabled: true, now: 100, openDelay: 0.15, closeDelay: 0.35)
        assert(deadlineIntent.deadline(openDelay: 0.15, closeDelay: 0.35) == 100.15, "Entering schedules an open-delay wakeup")
        deadlineIntent.entered = nil; deadlineIntent.exited = 200
        assert(deadlineIntent.deadline(openDelay: 0.15, closeDelay: 0.35) == 200.35, "Exiting schedules a close-delay wakeup")
        assert(!CompactBounce.needsGlobalPointerMonitor(expanded: false, bounced: false, intentActive: false, insideStage: false),
               "Resting in compact mode detaches the global mouse-move monitor")
        assert(CompactBounce.needsGlobalPointerMonitor(expanded: true, bounced: false, intentActive: false))
        assert(CompactBounce.needsGlobalPointerMonitor(expanded: false, bounced: true, intentActive: false))
        assert(CompactBounce.needsGlobalPointerMonitor(expanded: false, bounced: false, intentActive: true))
        assert(CompactBounce.needsGlobalPointerMonitor(expanded: false, bounced: false, intentActive: false, insideStage: true))
        // MediaRefreshPlan throttles background AppleScript polling when collapsed.
        assert(MediaRefreshPlan.shouldRefresh(poll: 1, presentation: .preview, tab: 0, player: "Music")
               && MediaRefreshPlan.shouldRefresh(poll: 2, presentation: .full, tab: IslandTab.music.rawValue, player: "Music"),
               "Preview and the Music tab refresh every tick")
        assert(MediaRefreshPlan.shouldRefresh(poll: 1, presentation: .compact, tab: 0, player: "Firefox"),
               "Firefox refreshes every tick because it publishes no distributed notifications")
        assert(!MediaRefreshPlan.shouldRefresh(poll: 1, presentation: .compact, tab: 0, player: "Music")
               && !MediaRefreshPlan.shouldRefresh(poll: 14, presentation: .compact, tab: 0, player: "Spotify"),
               "Collapsed native players skip intermediate ticks")
        assert(MediaRefreshPlan.shouldRefresh(poll: 15, presentation: .compact, tab: 0, player: "Spotify")
               && MediaRefreshPlan.shouldRefresh(poll: 30, presentation: .full, tab: IslandTab.focus.rawValue, player: "Music"),
               "Collapsed or non-Music panels refresh every 15th poll")
        // The sampler samples at the rate the panel can show, and walks processes only for the
        // section that draws them.
        assert(TelemetryCadence.interval(presentation: .compact) == 3
               && TelemetryCadence.interval(presentation: .preview) == 1
               && TelemetryCadence.interval(presentation: .full) == 1,
               "A closed panel samples a third as often")
        assert(!TelemetryCadence.detailWanted(presentation: .compact, tab: IslandTab.system.rawValue, telemetryMenu: false),
               "A closed panel never walks the process table, even on the System section")
        assert(TelemetryCadence.detailWanted(presentation: .full, tab: IslandTab.system.rawValue, telemetryMenu: false)
               && !TelemetryCadence.detailWanted(presentation: .full, tab: IslandTab.focus.rawValue, telemetryMenu: false)
               && TelemetryCadence.detailWanted(presentation: .full, tab: IslandTab.focus.rawValue, telemetryMenu: true),
               "The System section and the telemetry menu are the only things that draw it")
        assert(BluetoothPollPlan.interval(presentation: .compact) == 300
               && BluetoothPollPlan.interval(presentation: .preview) == 30
               && BluetoothPollPlan.interval(presentation: .full) == 30,
               "The profile sweep runs a tenth as often while the panel is shut")
        // Spotify artwork URL parsing and HTTPS CDN validation.
        let spotifySnap = MediaSnapshot(
            ["Midnight", "Coldplay", "Ghost Stories", "playing", "spotify:track:456",
             "294.0", "18.4", "false", "off", "na", "https://i.scdn.co/image/ab67616d0000b2731234"]
                .joined(separator: MediaSnapshot.separator))
        assert(spotifySnap?.artworkURL?.host == "i.scdn.co")
        assert(MediaSnapshot.validatedArtworkURL("https://mosaic.scdn.co/640/abc")?.host == "mosaic.scdn.co")
        assert(MediaSnapshot.validatedArtworkURL("https://image-cdn-ak.spotifycdn.com/image/abc")?.host == "image-cdn-ak.spotifycdn.com")
        assert(MediaSnapshot.validatedArtworkURL("http://i.scdn.co/image/abc") == nil, "Plain HTTP is rejected")
        assert(MediaSnapshot.validatedArtworkURL("https://evil.example.com/image/abc") == nil, "Non-Spotify hosts are rejected")
        // GlobalShortcutSpec resolution and toggle semantics.
        assert(GlobalShortcutSpec.resolve("bogus") == .off)
        assert(GlobalShortcutSpec.resolve("Option-Space") == .optionSpace && GlobalShortcutSpec.optionSpace.binding?.keyCode == 49)
        assert(GlobalShortcutSpec.shouldExpand(from: .compact) && GlobalShortcutSpec.shouldExpand(from: .preview))
        assert(!GlobalShortcutSpec.shouldExpand(from: .full))
        // Quick-add reminder normalization and drag-to-notch proximity detection.
        assert(ReminderPlanner.normalizedTitle("   ") == nil)
        assert(ReminderPlanner.normalizedTitle("  Buy milk \n") == "Buy milk")
        let notchRect = CGRect(x: 600, y: 968, width: 185, height: 32)
        assert(DragDropRules.isApproachingNotch(point: CGPoint(x: 680, y: 930), notchRect: notchRect),
               "A file drag approaching within the proximity margin triggers the Shelf drop zone")
        assert(!DragDropRules.isApproachingNotch(point: CGPoint(x: 200, y: 400), notchRect: notchRect),
               "A drag far away from the notch leaves the panel alone")
        // 1. Keyboard navigation: ⌘1–⌘9, ⌘[/⌘], ⌘G, and / to focus search.
        let tabs = [0, 1, 7, 8, 6]
        assert(KeyboardNavigation.action(characters: "1", command: true, editingText: false, currentTab: 0, displayTabs: tabs) == .selectTab(0))
        assert(KeyboardNavigation.action(characters: "4", command: true, editingText: false, currentTab: 0, displayTabs: tabs) == .selectTab(8))
        assert(KeyboardNavigation.action(characters: "9", command: true, editingText: false, currentTab: 0, displayTabs: tabs) == nil)
        assert(KeyboardNavigation.action(characters: "[", command: true, editingText: false, currentTab: 0, displayTabs: tabs) == .cycleTab(6))
        assert(KeyboardNavigation.action(characters: "]", command: true, editingText: false, currentTab: 6, displayTabs: tabs) == .cycleTab(0))
        assert(KeyboardNavigation.action(characters: "g", command: true, editingText: false, currentTab: 0, displayTabs: tabs) == .toggleSectionsGallery)
        assert(KeyboardNavigation.action(characters: "/", command: false, editingText: false, currentTab: 8, displayTabs: tabs) == .focusSearch)
        assert(KeyboardNavigation.action(characters: "/", command: false, editingText: true, currentTab: 8, displayTabs: tabs) == nil,
               "Typing / inside an active text field must not hijack input")
        // 2. Calendar agenda scope filtering (Next, Today, Tomorrow) and running progress.
        let agendaNow = Calendar.current.startOfDay(for: Date()).addingTimeInterval(10 * 3600)
        let runningEv = CalendarEventSnapshot(id: "run", title: "Standup", start: agendaNow.addingTimeInterval(-900), end: agendaNow.addingTimeInterval(900))
        let tomorrowEv = CalendarEventSnapshot(id: "tmw", title: "Planning", start: agendaNow.addingTimeInterval(24 * 3600), end: agendaNow.addingTimeInterval(25 * 3600))
        assert(CalendarPlanner.events(for: .today, in: [runningEv, tomorrowEv], now: agendaNow).map(\.id) == ["run"])
        assert(CalendarPlanner.events(for: .tomorrow, in: [runningEv, tomorrowEv], now: agendaNow).map(\.id) == ["tmw"])
        assert(CalendarPlanner.events(for: .upcoming, in: [runningEv, tomorrowEv], now: agendaNow).map(\.id) == ["run", "tmw"])
        let runProgress = CalendarPlanner.runningProgress(for: runningEv, now: agendaNow)
        assert(runProgress != nil && abs((runProgress ?? 0) - 0.5) < 0.01)
        assert(CalendarPlanner.runningProgress(for: tomorrowEv, now: agendaNow) == nil)
        // 3. Focus break mode and task binding.
        var breakSession = FocusSession()
        breakSession.startBreak(minutes: 5, now: agendaNow)
        assert(breakSession.isBreak && breakSession.running && breakSession.duration == 300)
        let focusTasks = [
            ReminderSnapshot(id: "t1", title: "First task", due: agendaNow.addingTimeInterval(600), hasTime: true),
            ReminderSnapshot(id: "t2", title: "Second task", due: agendaNow.addingTimeInterval(1200), hasTime: true),
        ]
        assert(FocusTaskPlanner.resolvedTask(pinnedID: nil, reminders: focusTasks, now: agendaNow)?.id == "t1")
        assert(FocusTaskPlanner.resolvedTask(pinnedID: "t2", reminders: focusTasks, now: agendaNow)?.id == "t2")
        assert(FocusTaskPlanner.cycledTaskID(currentID: "t1", reminders: focusTasks, now: agendaNow) == "t2")
        assert(FocusTaskPlanner.cycledTaskID(currentID: "t2", reminders: focusTasks, now: agendaNow) == "t1")
        // 4. Interactive weather unit toggle & wind/humidity formatting.
        assert(WeatherUnit.celsius.toggled == .fahrenheit && WeatherUnit.fahrenheit.toggled == .celsius)
        assert(WeatherPlanner.windText(20, unit: .celsius) == "20 km/h")
        assert(WeatherPlanner.windText(20, unit: .fahrenheit) == "12 mph")
        assert(WeatherPlanner.humidityText(72) == "72%")
        // 5. Smart hover preview priority (music playing -> download -> focus -> calendar -> music).
        assert(PeekPlanner.kind(playing: true, hasPlayer: true, hasDownloads: true, hasFocusActivity: true, hasCalendarPeek: true) == .music)
        assert(PeekPlanner.kind(playing: false, hasPlayer: true, hasDownloads: true, hasFocusActivity: true, hasCalendarPeek: true) == .download)
        assert(PeekPlanner.kind(playing: false, hasPlayer: true, hasDownloads: false, hasFocusActivity: true, hasCalendarPeek: true) == .focus)
        assert(PeekPlanner.kind(playing: false, hasPlayer: false, hasDownloads: false, hasFocusActivity: false, hasCalendarPeek: true) == .calendar)
        assert(PeekPlanner.kind(playing: true, hasPlayer: true, hasDownloads: true, hasFocusActivity: true, hasCalendarPeek: true, isWatching: true) == .watch)

        // Screen watch rules: window filtering & target dimensions
        assert(!ScreenWatchRules.shouldIncludeWindow(title: "Island", appName: "Island", width: 400, height: 300, isIsland: true))
        assert(!ScreenWatchRules.shouldIncludeWindow(title: "Mini", appName: "App", width: 50, height: 50, isIsland: false))
        assert(!ScreenWatchRules.shouldIncludeWindow(title: "", appName: "", width: 500, height: 400, isIsland: false))
        assert(ScreenWatchRules.shouldIncludeWindow(title: "Terminal", appName: "Terminal", width: 800, height: 600, isIsland: false))

        let dims1 = ScreenWatchRules.targetDimensions(windowWidth: 1920, windowHeight: 1080, maxWidth: 640, maxHeight: 400)
        assert(dims1.width == 640 && dims1.height == 360)
        let dims2 = ScreenWatchRules.targetDimensions(windowWidth: 500, windowHeight: 1000, maxWidth: 640, maxHeight: 400)
        assert(dims2.height == 400 && dims2.width == 200)
        // A collapsed panel cannot draw the capture, so the stream runs at a tenth of the rate.
        assert(ScreenWatchRules.frameRate(panelVisible: true) == 10)
        assert(ScreenWatchRules.frameRate(panelVisible: false) == 1)
        // 6. Keep Awake duration badges.
        assert(AwakeDuration.badgeText(minutes: 30, indefinite: false) == "30m")
        assert(AwakeDuration.badgeText(minutes: 90, indefinite: false) == "1h30m")
        assert(AwakeDuration.badgeText(minutes: 0, indefinite: true) == "∞")
        // 7. Shelf batch summary and archive destination collision avoidance.
        let f1 = URL(fileURLWithPath: "/tmp/doc1.pdf")
        let f2 = URL(fileURLWithPath: "/tmp/doc2.pdf")
        assert(ShelfRules.summaryText(files: [f1, f2], selected: [f1], sizeOf: { _ in 1_048_576 }).hasPrefix("1 selected · "))
        assert(ShelfRules.archiveDestination(for: [f1], exists: { $0.path == "/tmp/doc1.zip" })?.lastPathComponent == "doc1 2.zip")
        assert(ShelfRules.archiveDestination(for: [f1, f2], exists: { _ in false })?.lastPathComponent == "Shelf Archive.zip")
        // 8. Artwork palette extraction picks vibrant samples and rejects grayscale/dark covers.
        assert(ArtworkPalette.vibrantRGB(samples: [(0.1, 0.1, 0.1), (0.5, 0.5, 0.5), (0.95, 0.95, 0.95)]) == nil,
               "Grayscale samples leave the theme accent in charge")
        let vibrant = ArtworkPalette.vibrantRGB(samples: [(0.12, 0.12, 0.14), (0.85, 0.22, 0.45)])
        assert(vibrant != nil && (vibrant?.r ?? 0) > (vibrant?.g ?? 1),
               "Vibrant sample is selected and boosted for dark backgrounds")
        print("PASS: artwork palette extraction")
        // 9. The undo pill's title fits one 14pt header line without pushing the buttons.
        assert(ReminderPlanner.undoTitle("Buy milk") == "Buy milk")
        assert(ReminderPlanner.undoTitle("  Send the report to Wei  ") == "Send the report to Wei")
        assert(ReminderPlanner.undoTitle("") == "Untitled reminder")
        assert(ReminderPlanner.undoTitle("   ") == "Untitled reminder")
        let longTitle = ReminderPlanner.undoTitle("Book the dental appointment for next Tuesday")
        assert(longTitle.count <= ReminderPlanner.undoTitleLimit && longTitle.hasSuffix("…"),
               "A long title is cut to the pill's limit and says so")
        assert(!longTitle.hasSuffix(" …"), "No space is left stranded before the ellipsis")
        assert(ReminderPlanner.undoTitle(String(repeating: "a", count: ReminderPlanner.undoTitleLimit)).count == ReminderPlanner.undoTitleLimit,
               "A title exactly at the limit is not cut")
        print("PASS: undo pill title fits the header line")
        // 10. Quick-add reads a trailing date and time and leaves the rest of the title alone.
        var quickCal = Calendar(identifier: .gregorian)
        quickCal.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let quickNow = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 10, minute: 0))!
        let tomorrow3 = ReminderPlanner.parseDraft("Send report tomorrow 3pm", now: quickNow, calendar: quickCal)
        assert(tomorrow3?.title == "Send report")
        assert(tomorrow3?.due?.day == 8 && tomorrow3?.due?.hour == 15 && tomorrow3?.due?.minute == 0)
        assert(ReminderPlanner.parseDraft("Send report 3pm tomorrow", now: quickNow, calendar: quickCal) == tomorrow3,
               "The date and the time can arrive in either order")
        let dinner = ReminderPlanner.parseDraft("Dinner tonight 9pm", now: quickNow, calendar: quickCal)
        assert(dinner?.title == "Dinner" && dinner?.due?.hour == 21 && dinner?.due?.day == 7)
        let tonight = ReminderPlanner.parseDraft("Wash up tonight", now: quickNow, calendar: quickCal)
        assert(tonight?.due?.hour == 20 && tonight?.due?.minute == 0,
               "Tonight means eight in the evening, not midnight")
        let dayOnly = ReminderPlanner.parseDraft("Call the bank tomorrow", now: quickNow, calendar: quickCal)
        assert(dayOnly?.title == "Call the bank" && dayOnly?.due?.day == 8 && dayOnly?.due?.hour == nil,
               "A day with no time leaves hour unset, so the row says Tomorrow rather than a time")
        assert(ReminderPlanner.parseDraft("Buy milk", now: quickNow, calendar: quickCal) == ReminderPlanner.Draft(title: "Buy milk", due: nil))
        assert(ReminderPlanner.parseDraft("tomorrow 3pm", now: quickNow, calendar: quickCal) == nil,
               "A date with no title is not a reminder")
        let pastTime = ReminderPlanner.parseDraft("Standup 9:30", now: quickNow, calendar: quickCal)
        assert(pastTime?.title == "Standup" && pastTime?.due?.hour == 9 && pastTime?.due?.minute == 30 && pastTime?.due?.day == 8,
               "A time that already passed today means tomorrow")
        let ahead = ReminderPlanner.parseDraft("Lunch 13:00", now: quickNow, calendar: quickCal)
        assert(ahead?.title == "Lunch" && ahead?.due?.day == 7 && ahead?.due?.hour == 13,
               "A time still ahead of now means today")
        assert(ReminderPlanner.parseDraft("Buy 2 apples", now: quickNow, calendar: quickCal) == ReminderPlanner.Draft(title: "Buy 2 apples", due: nil),
               "A bare number is a quantity, not a time")
        assert(ReminderPlanner.parseDraft("Call 25:00", now: quickNow, calendar: quickCal) == ReminderPlanner.Draft(title: "Call 25:00", due: nil),
               "An impossible time stays in the title instead of becoming a wrong date")
        let spaced = ReminderPlanner.parseDraft("Call 5 pm", now: quickNow, calendar: quickCal)
        assert(spaced?.title == "Call" && spaced?.due?.hour == 17, "A spaced meridiem is still one time")
        assert(ReminderPlanner.parseDraft("Deploy 12am", now: quickNow, calendar: quickCal)?.due?.hour == 0, "12am is midnight")
        assert(ReminderPlanner.parseDraft("Deploy 12pm", now: quickNow, calendar: quickCal)?.due?.hour == 12, "12pm is noon")
        // Weekdays and real dates: "wednesday at 3pm" and "12 Dec" are what people actually type.
        let wednesday = ReminderPlanner.parseDraft("Standup wednesday at 3pm", now: quickNow, calendar: quickCal)
        assert(wednesday?.title == "Standup" && wednesday?.due?.hour == 15)
        assert(wednesday?.due?.day == 11, "Wednesday means the one coming, not the one behind us")
        assert(ReminderPlanner.parseDraft("Standup wed at 9:30", now: quickNow, calendar: quickCal)?.due?.minute == 30,
               "A three-letter weekday works too")
        assert(ReminderPlanner.parseDraft("Review next friday 2pm", now: quickNow, calendar: quickCal)?.due?.day == 20,
               "“next” is the week after the coming one")
        let wednesdayNow = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 16, minute: 0))!
        assert(ReminderPlanner.parseDraft("Standup wednesday at 3pm", now: wednesdayNow, calendar: quickCal)?.due?.day == 18,
               "Said on the day, after the time, a weekday rolls a week")
        let dayMonth = ReminderPlanner.parseDraft("Renew 12 Dec", now: quickNow, calendar: quickCal)
        assert(dayMonth?.title == "Renew" && dayMonth?.due?.month == 12 && dayMonth?.due?.day == 12 && dayMonth?.due?.hour == nil)
        let monthDay = ReminderPlanner.parseDraft("Renew Dec 12 at 4pm", now: quickNow, calendar: quickCal)
        assert(monthDay?.due?.month == 12 && monthDay?.due?.day == 12 && monthDay?.due?.hour == 16)
        let slashed = ReminderPlanner.parseDraft("Pay 12/12", now: quickNow, calendar: quickCal)
        assert(slashed?.due?.month == 12 && slashed?.due?.day == 12 && slashed?.due?.hour == nil)
        assert(ReminderPlanner.parseDraft("Pay 3/4", now: quickNow, calendar: quickCal)?.due?.month == 4,
               "A slash date is day first, as written here: 3 April")
        let isoDate = ReminderPlanner.parseDraft("File 2026-12-12 3pm", now: quickNow, calendar: quickCal)
        assert(isoDate?.due?.year == 2026 && isoDate?.due?.month == 12 && isoDate?.due?.day == 12 && isoDate?.due?.hour == 15)
        let ordinalDate = ReminderPlanner.parseDraft("Call the 12th", now: quickNow, calendar: quickCal)
        assert(ordinalDate?.title == "Call" && ordinalDate?.due?.day == 12 && ordinalDate?.due?.month == 11)
        let nextYear = ReminderPlanner.parseDraft("Trip 1 Jan", now: quickNow, calendar: quickCal)
        assert(nextYear?.due?.year == 2027 && nextYear?.due?.month == 1 && nextYear?.due?.day == 1,
               "A month and day already behind us means next year")
        assert(ReminderPlanner.parseDraft("Version 1.2.3", now: quickNow, calendar: quickCal) == ReminderPlanner.Draft(title: "Version 1.2.3", due: nil),
               "A version number is not a date")
        assert(ReminderPlanner.parseDraft("Section 3-4", now: quickNow, calendar: quickCal) == ReminderPlanner.Draft(title: "Section 3-4", due: nil),
               "A range is not a date")
        // A joining word between the date and the time must not end the scan.
        let spoken = ReminderPlanner.parseDraft("Send report tomorrow at 3pm", now: quickNow, calendar: quickCal)
        assert(spoken?.title == "Send report" && spoken?.due?.day == 8 && spoken?.due?.hour == 15,
               "“tomorrow at 3pm” is tomorrow, and “at” is not part of the title")
        assert(ReminderPlanner.parseDraft("Call by 4pm", now: quickNow, calendar: quickCal)?.title == "Call", "“by” joins like “at”")
        assert(ReminderPlanner.parseDraft("Renew on tomorrow", now: quickNow, calendar: quickCal)?.due?.day == 8, "“on” before a day is consumed too")
        assert(ReminderPlanner.parseDraft("Standup @9am", now: quickNow, calendar: quickCal)?.due?.hour == 9, "An at-sign belongs to the time")
        assert(ReminderPlanner.parseDraft("  Send   it  tomorrow ", now: quickNow, calendar: quickCal)?.title == "Send it",
               "Runs of whitespace collapse and the trailing word is still read")
        if let tomorrow3 {
            assert(ReminderPlanner.draftLabel(tomorrow3, now: quickNow, calendar: quickCal) == "Tomorrow",
                   "The badge says what the row will say")
        }
        print("PASS: quick-add date and time words")
        // 11. The collapsed notch's wings come from one ordered table.
        assert(CompactWings.leading.map(\.tab) == [.music, .focus],
               "The leading wing answers what is on: playback, then the session")
        assert(CompactWings.trailing.map(\.tab) == [.calendar, .focus, .music, .mixer, .downloads],
               "A meeting about to start outranks everything, then the session, playback, mixer, downloads")
        assert(CompactWings.idle.map(\.tab) == [.calendar, .weather],
               "An idle wing points at the section with something to say")
        for wing in [CompactWings.Wing.leading, .trailing] {
            let wingRules = wing == .leading ? CompactWings.leading : CompactWings.trailing
            for (earlier, later) in zip(wingRules, wingRules.dropFirst()) {
                var wingBoth = CompactWings.Context()
                wingBoth.set(earlier.signal)
                wingBoth.set(later.signal)
                assert(CompactWings.pick(for: wing, in: wingBoth).tab == earlier.tab,
                       "\(earlier.tab.title) outranks \(later.tab.title) in the \(wing) wing")
            }
            for wingRule in wingRules {
                var wingOnly = CompactWings.Context()
                wingOnly.set(wingRule.signal)
                let wingPick = CompactWings.pick(for: wing, in: wingOnly)
                assert(wingPick.tab == wingRule.tab && wingPick.signal == wingRule.signal,
                       "\(wingRule.tab.title) is reachable on its own in the \(wing) wing")
            }
        }
        // Every combination of signals: a wing either names a reason that is really set, or
        // falls back to the default section. This is the assertion a new section gets for free.
        for bits in 0..<(1 << 7) {
            var wingContext = CompactWings.Context()
            wingContext.playing = bits & 1 != 0
            wingContext.session = bits & 2 != 0
            wingContext.urgentCalendar = bits & 4 != 0
            wingContext.calendar = bits & 8 != 0
            wingContext.weather = bits & 16 != 0
            wingContext.mixer = bits & 32 != 0
            wingContext.downloads = bits & 64 != 0
            for wing in [CompactWings.Wing.leading, .trailing] {
                let wingPick = CompactWings.pick(for: wing, in: wingContext)
                if let signal = wingPick.signal {
                    assert(wingContext.isSet(signal), "A wing's reason has to be present: \(signal)")
                } else {
                    assert(wingPick.tab == wingContext.fallback,
                           "With no reason at all, a wing falls back to the default section")
                }
            }
        }
        var awakeOnly = CompactWings.Context()
        awakeOnly.awake = true
        assert(CompactWings.showsActivity(awakeOnly), "Keep Awake asks for the wings' room")
        assert(CompactWings.pick(for: .leading, in: awakeOnly).signal == nil,
               "…but it has no wing of its own")
        assert(!CompactWings.showsActivity(CompactWings.Context()), "An idle notch shows nothing")
        print("PASS: compact wing ordering lives in one table")
        // 12. The reschedule menu lands where it says it will.
        var snoozeCal = Calendar(identifier: .gregorian)
        snoozeCal.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let snoozeNow = snoozeCal.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 10, minute: 15))!
        let inTwo = ReminderPlanner.Snooze.inTwoHours.due(now: snoozeNow, calendar: snoozeCal)
        assert(inTwo.day == 8 && inTwo.hour == 12 && inTwo.minute == 15 && inTwo.second == 0,
               "In 2 hours keeps the minutes you were at")
        let evening = ReminderPlanner.Snooze.tonight
        assert(evening.title(now: snoozeNow, calendar: snoozeCal) == "Tonight")
        let tonightDue = evening.due(now: snoozeNow, calendar: snoozeCal)
        assert(tonightDue.day == 8 && tonightDue.hour == 20 && tonightDue.minute == 0)
        let lateNow = snoozeCal.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 21, minute: 0))!
        assert(evening.title(now: lateNow, calendar: snoozeCal) == "Tomorrow evening",
               "Past the cutoff there is no evening left, and the menu says so")
        let lateDue = evening.due(now: lateNow, calendar: snoozeCal)
        assert(lateDue.day == 9 && lateDue.hour == 20, "…and it pushes to tomorrow, not into the past")
        let morning = ReminderPlanner.Snooze.tomorrowMorning.due(now: snoozeNow, calendar: snoozeCal)
        assert(morning.day == 9 && morning.hour == 9 && morning.minute == 0)
        let week = ReminderPlanner.Snooze.nextWeek.due(now: snoozeNow, calendar: snoozeCal)
        assert(week.day == 15 && week.hour == 9 && week.minute == 0)
        for choice in ReminderPlanner.Snooze.allCases {
            let parts = choice.due(now: snoozeNow, calendar: snoozeCal)
            assert(parts.year != nil && parts.hour != nil && parts.minute != nil,
                   "\(choice.title(now: snoozeNow, calendar: snoozeCal)) is a timed date, so the row shows a time")
        }
        print("PASS: reschedule choices land where the menu says")
        // 13. "Tonight" is one rule, whether it is typed or picked from the menu.
        let lateEvening = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 21, minute: 0))!
        let typedTonight = ReminderPlanner.parseDraft("Wash up tonight", now: lateEvening, calendar: quickCal)
        let pickedTonight = ReminderPlanner.Snooze.tonight.due(now: lateEvening, calendar: quickCal)
        assert(typedTonight?.due?.day == 8 && typedTonight?.due?.hour == 20,
               "Typed at nine in the evening, tonight means tomorrow's evening")
        assert(typedTonight?.due?.day == pickedTonight.day && typedTonight?.due?.hour == pickedTonight.hour,
               "Typing tonight and picking it from the menu agree")
        let stillTonight = ReminderPlanner.parseDraft("Wash up tonight 11pm", now: lateEvening, calendar: quickCal)
        assert(stillTonight?.due?.day == 7 && stillTonight?.due?.hour == 23,
               "A time written with tonight decides for itself")
        // The cutoff is the hour "tonight" points at, not half an hour before it: at 19:31 the
        // evening is still ahead, and pushing the task to tomorrow loses it.
        let earlyEvening = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 19, minute: 31))!
        let earlyTonight = ReminderPlanner.parseDraft("Wash up tonight", now: earlyEvening, calendar: quickCal)
        let earlyPick = ReminderPlanner.Snooze.tonight.due(now: earlyEvening, calendar: quickCal)
        assert(earlyTonight?.due?.day == 7 && earlyTonight?.due?.hour == 20,
               "At 19:31 tonight is still tonight")
        assert(earlyPick.day == 7 && earlyPick.hour == 20,
               "And the menu offers the same evening it names")
        let justPast = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 20, minute: 10))!
        let goneTonight = ReminderPlanner.parseDraft("Wash up tonight", now: justPast, calendar: quickCal)
        assert(goneTonight?.due?.day == 8 && goneTonight?.due?.hour == 20,
               "Once 20:00 has gone, tonight is tomorrow's evening")
        let tomorrowMorningEvent = CalendarEventSnapshot(
            id: "tomorrow", title: "Standup",
            start: quickCal.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 9, minute: 0))!,
            end: quickCal.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 9, minute: 30))!)
        let lateNight = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 23, minute: 50))!
        assert(CalendarPlanner.relativeLabel(for: tomorrowMorningEvent, now: lateNight, calendar: quickCal) == "Tomorrow",
               "A label built for a passed-in time says tomorrow, whatever the clock says")
        print("PASS: tonight is one rule in the parser and the menu")
        // 14. A typed line becomes the event it says it is.
        let eventNow = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 10, minute: 0))!
        let lunch = CalendarPlanner.draft(from: "Lunch friday 12pm", now: eventNow, calendar: quickCal)
        assert(lunch?.title == "Lunch" && lunch?.allDay == false && lunch?.start.hour == 12 && lunch?.start.day == 13,
               "A time makes a timed event on the coming Friday")
        assert(CalendarPlanner.defaultEventMinutes == 60)
        let trip = CalendarPlanner.draft(from: "Trip 12 Dec", now: eventNow, calendar: quickCal)
        assert(trip?.allDay == true && trip?.start.month == 12 && trip?.start.day == 12 && trip?.start.hour == nil,
               "A day with no time is an all-day event")
        let coffee = CalendarPlanner.draft(from: "Coffee with Wei", now: eventNow, calendar: quickCal)
        assert(coffee?.title == "Coffee with Wei" && coffee?.allDay == false
               && coffee?.start.hour == 11 && coffee?.start.minute == 0,
               "No date at all lands on the next full hour")
        let lateCoffeeNow = quickCal.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 23, minute: 30))!
        let lateCoffee = CalendarPlanner.draft(from: "Coffee", now: lateCoffeeNow, calendar: quickCal)
        assert(lateCoffee?.start.day == 8 && lateCoffee?.start.hour == 0, "The next full hour can be tomorrow")
        if let lunch {
            assert(CalendarPlanner.draftLabel(lunch, now: eventNow, calendar: quickCal) == "Fri",
                   "The badge says which day the event lands on")
        }
        if let trip {
            assert(CalendarPlanner.draftLabel(trip, now: eventNow, calendar: quickCal).hasSuffix("· all day"),
                   "An all-day event says so")
        }
        print("PASS: a typed line becomes the event it describes")
        // 15. A range sets both ends, in the shapes people write.
        let range = CalendarPlanner.draft(from: "Lunch friday 13:00 to 15:00", now: eventNow, calendar: quickCal)
        assert(range?.title == "Lunch" && range?.allDay == false)
        assert(range?.start.hour == 13 && range?.start.minute == 0 && range?.start.day == 13)
        assert(range?.end?.hour == 15 && range?.end?.minute == 0 && range?.end?.day == 13)
        let dashed = CalendarPlanner.draft(from: "Lunch friday 1pm-3pm", now: eventNow, calendar: quickCal)
        assert(dashed?.start.hour == 13 && dashed?.end?.hour == 15,
               "A dash between two times is a range")
        let fromTo = CalendarPlanner.draft(from: "Sync friday from 13:00 to 15:00", now: eventNow, calendar: quickCal)
        assert(fromTo?.title == "Sync" && fromTo?.start.hour == 13 && fromTo?.end?.hour == 15,
               "“from … to …” is the same range")
        let overnight = CalendarPlanner.draft(from: "Party 23:00 to 01:00", now: eventNow, calendar: quickCal)
        assert(overnight?.start.hour == 23 && overnight?.end?.hour == 1 && overnight?.end?.day == 8,
               "A range that ends before it starts is overnight")
        let rangeNoDay = CalendarPlanner.draft(from: "Lunch 13:00 to 15:00", now: eventNow, calendar: quickCal)
        assert(rangeNoDay?.start.day == 7 && rangeNoDay?.start.hour == 13 && rangeNoDay?.end?.hour == 15,
               "A range with no day is the next time that range starts")
        if let range {
            let label = CalendarPlanner.draftLabel(range, now: eventNow, calendar: quickCal)
            assert(label.hasPrefix("Fri ") && label.contains("–"), "The badge shows the range: \(label)")
        }
        print("PASS: a time range sets both ends")
        // 16. Edge cases both quick-add fields got wrong.
        let punctuated = ReminderPlanner.parseDraft("Send report tomorrow.", now: quickNow, calendar: quickCal)
        assert(punctuated?.title == "Send report" && punctuated?.due?.day == 8 && punctuated?.due?.hour == nil,
               "A full stop is not part of the date")
        assert(ReminderPlanner.parseDraft("Call 3pm.", now: quickNow, calendar: quickCal)?.due?.hour == 15,
               "Neither is one after a time")
        assert(ReminderPlanner.parseDraft("Call friday!", now: quickNow, calendar: quickCal)?.due?.day == 13)
        let twoDays = ReminderPlanner.parseDraft("tomorrow friday", now: quickNow, calendar: quickCal)
        assert(twoDays?.due == nil && twoDays?.title == "tomorrow friday",
               "Two dates contradict each other, so the line is left alone rather than guessed at")
        let twoTimes = ReminderPlanner.parseDraft("Send report tomorrow 3pm 5pm", now: quickNow, calendar: quickCal)
        assert(twoTimes?.due == nil, "Two times likewise")
        let taskRange = ReminderPlanner.parseDraft("Meeting 13:00 to 15:00", now: quickNow, calendar: quickCal)
        assert(taskRange?.due?.hour == 13 && taskRange?.end?.hour == 15,
               "A reminder takes a range's start and keeps the end for an event")
        assert(ReminderPlanner.parseDraft("Call mom in 2 hours", now: quickNow, calendar: quickCal)?.due?.hour == 12)
        assert(ReminderPlanner.parseDraft("Call mom in 30 minutes", now: quickNow, calendar: quickCal)?.due?.minute == 30)
        assert(ReminderPlanner.parseDraft("Lunch at noon", now: quickNow, calendar: quickCal)?.due?.hour == 12)
        assert(ReminderPlanner.parseDraft("Dinner tomorrow night", now: quickNow, calendar: quickCal)?.due?.hour == 20,
               "A named part of the day is a time")
        assert(ReminderPlanner.parseDraft("Renew 12th Dec", now: quickNow, calendar: quickCal)?.due?.day == 12,
               "An ordinal works in front of a month")
        assert(ReminderPlanner.parseDraft("Renew Dec 12th", now: quickNow, calendar: quickCal)?.due?.month == 12,
               "…and after it, without landing in the wrong month")
        let yearFirst = ReminderPlanner.parseDraft("Pay 2026/12/12", now: quickNow, calendar: quickCal)
        assert(yearFirst?.due?.year == 2026 && yearFirst?.due?.month == 12 && yearFirst?.due?.day == 12)
        assert(ReminderPlanner.parseDraft("Planning next week", now: quickNow, calendar: quickCal)?.due?.day == 14)
        assert(ReminderPlanner.parseDraft(".", now: quickNow, calendar: quickCal) == nil,
               "Punctuation alone is not a reminder")
        assert(ReminderPlanner.parseDraft("tomorrow 3", now: quickNow, calendar: quickCal)?.due == nil,
               "A bare hour after a day stays in the title")
        let rangeFirst = CalendarPlanner.draft(from: "Lunch 13:00-15:00 tomorrow", now: eventNow, calendar: quickCal)
        assert(rangeFirst?.start.day == 8 && rangeFirst?.start.hour == 13 && rangeFirst?.end?.hour == 15,
               "The day can come after the range")
        let equalRange = CalendarPlanner.draft(from: "Class 13:00 to 13:00", now: eventNow, calendar: quickCal)
        assert(equalRange?.start.hour == 13 && equalRange?.end == nil,
               "A range that is not a range falls back to the default hour, not 24 hours")
        let bareEnd = CalendarPlanner.draft(from: "Meeting w/ Sam 2-3pm", now: eventNow, calendar: quickCal)
        assert(bareEnd?.start.hour == 14 && bareEnd?.end?.hour == 15,
               "A bare hour borrows the meridiem of the other side")
        let punctuatedRange = CalendarPlanner.draft(from: "Lunch friday 13:00 to 15:00.", now: eventNow, calendar: quickCal)
        assert(punctuatedRange?.start.hour == 13 && punctuatedRange?.end?.hour == 15)
        let danglingTo = CalendarPlanner.draft(from: "Meet 13:00 to", now: eventNow, calendar: quickCal)
        assert(danglingTo?.title == "Meet" && danglingTo?.start.hour == 13,
               "A dangling joining word is noise, not part of the title")
        print("PASS: edge cases in both quick-add fields")
        // 17. A day on both sides of a joining word is a span, not two dates that fight.
        let spanLunch = CalendarPlanner.draft(from: "Lunch monday to friday", now: eventNow, calendar: quickCal)
        assert(spanLunch?.title == "Lunch",
               "The words that named the span leave the title")
        assert(spanLunch?.allDay == true && spanLunch?.start.day == 9 && spanLunch?.start.hour == nil,
               "A weekday span starts on the first day written, all day")
        assert(spanLunch?.end?.day == 14 && spanLunch?.end?.hour == 0,
               "EventKit wants the day after the last one, so Friday ends at Saturday midnight")
        let spanDash = CalendarPlanner.draft(from: "Lunch monday-friday", now: eventNow, calendar: quickCal)
        assert(spanDash?.start.day == 9 && spanDash?.end?.day == 14,
               "A span written with a dash reads the same as one written with the word")
        let wrappedSpan = CalendarPlanner.draft(from: "Trip friday to monday", now: eventNow, calendar: quickCal)
        assert(wrappedSpan?.start.day == 13 && wrappedSpan?.end?.day == 17,
               "An end day behind the start rolls forward a week, so the trip runs over the weekend")
        let dateSpan = CalendarPlanner.draft(from: "Lunch 12 Dec to 15 Dec", now: eventNow, calendar: quickCal)
        assert(dateSpan?.start.month == 12 && dateSpan?.start.day == 12
               && dateSpan?.end?.month == 12 && dateSpan?.end?.day == 16,
               "Two written dates span them rather than dropping the first into the title")
        let timedSpan = CalendarPlanner.draft(from: "Lunch monday to friday 13:00", now: eventNow, calendar: quickCal)
        assert(timedSpan?.allDay == false && timedSpan?.start.hour == 13
               && timedSpan?.end?.day == 13 && timedSpan?.end?.hour == 13,
               "A time written on a span runs to that time on the last day")
        let rangeAndSpan = CalendarPlanner.draft(from: "Lunch monday to thursday 13:00 to 15:00", now: eventNow, calendar: quickCal)
        assert(rangeAndSpan?.start.day == 9 && rangeAndSpan?.start.hour == 13
               && rangeAndSpan?.end?.day == 12 && rangeAndSpan?.end?.hour == 15,
               "A range and a span together keep both ends")
        let sameDaySpan = CalendarPlanner.draft(from: "Lunch monday to monday", now: eventNow, calendar: quickCal)
        assert(sameDaySpan?.start.day == 9 && sameDaySpan?.end == nil,
               "A span that begins and ends on one day is that day, not a week")
        assert(CalendarPlanner.draftLabel(spanLunch!, now: eventNow, calendar: quickCal) == "Mon 9 Nov – Fri 13 Nov · all day",
               "The badge names both ends, so a week cannot look like one day")
        let threeDays = ReminderPlanner.parseDraft("Lunch monday to friday to sunday", now: eventNow, calendar: quickCal)
        assert(threeDays?.due == nil && threeDays?.title == "Lunch monday to friday to sunday",
               "Three days is not a span, and the line says so by staying whole")
        let taskSpan = ReminderPlanner.parseDraft("Lunch monday to friday", now: eventNow, calendar: quickCal)
        assert(taskSpan?.title == "Lunch" && taskSpan?.due?.day == 9 && taskSpan?.due?.hour == nil,
               "A task takes the first day of a span; a task cannot run for five")
        print("PASS: a day on both sides of a joining word is a span")
        // 18. The words people put around a date, and how often they want it.
        let thisFriday = ReminderPlanner.parseDraft("Lunch this friday", now: eventNow, calendar: quickCal)
        assert(thisFriday?.title == "Lunch" && thisFriday?.due?.day == 13,
               "\"this friday\" is the coming one and the word leaves the title")
        let thisWeekend = ReminderPlanner.parseDraft("Lunch this weekend", now: eventNow, calendar: quickCal)
        assert(thisWeekend?.due?.day == 7, "Said on a Saturday, this weekend is already here")
        let nextWeekend = ReminderPlanner.parseDraft("Lunch next weekend", now: eventNow, calendar: quickCal)
        assert(nextWeekend?.due?.day == 14, "Next weekend is the Saturday after this one")
        let monthEnd = ReminderPlanner.parseDraft("Lunch end of month", now: eventNow, calendar: quickCal)
        assert(monthEnd?.due?.month == 11 && monthEnd?.due?.day == 30, "End of month is the last day of it")
        let inAWeek = ReminderPlanner.parseDraft("Lunch in a week", now: eventNow, calendar: quickCal)
        assert(inAWeek?.due?.day == 14, "\"in a week\" is a number with an article")
        let ofDecember = ReminderPlanner.parseDraft("Lunch 12th of December", now: eventNow, calendar: quickCal)
        assert(ofDecember?.due?.month == 12 && ofDecember?.due?.day == 12, "\"12th of December\" is how it is spoken")
        let dotted = ReminderPlanner.parseDraft("Lunch 3.30pm", now: eventNow, calendar: quickCal)
        assert(dotted?.due?.hour == 15 && dotted?.due?.minute == 30, "A dot where a colon goes is still a time")
        let bareAt = ReminderPlanner.parseDraft("Lunch at 3", now: eventNow, calendar: quickCal)
        assert(bareAt?.title == "Lunch" && bareAt?.due?.hour == 15, "A bare hour after \"at\" is the afternoon")
        let bareAfterDay = ReminderPlanner.parseDraft("Lunch tomorrow 3", now: eventNow, calendar: quickCal)
        assert(bareAfterDay?.due?.day == 8 && bareAfterDay?.due?.hour == 15,
               "A bare hour beside a day word is a time, not part of the title")
        let flat = ReminderPlanner.parseDraft("Lunch 0930", now: eventNow, calendar: quickCal)
        assert(flat?.due?.hour == 9 && flat?.due?.minute == 30, "0930 is a 24-hour time written flat")
        let eod = ReminderPlanner.parseDraft("Submit report eod", now: eventNow, calendar: quickCal)
        assert(eod?.title == "Submit report" && eod?.due?.hour == 18, "eod is the end of the working day")
        let duration = CalendarPlanner.draft(from: "Lunch 13:00 for 2 hours", now: eventNow, calendar: quickCal)
        assert(duration?.start.hour == 13 && duration?.end?.hour == 15, "\"for 2 hours\" sets the end")
        let articleDuration = CalendarPlanner.draft(from: "Lunch 1pm for an hour", now: eventNow, calendar: quickCal)
        assert(articleDuration?.end?.hour == 14, "\"for an hour\" is one hour")

        let everyMonday = ReminderPlanner.parseDraft("Standup every monday", now: eventNow, calendar: quickCal)
        assert(everyMonday?.title == "Standup", "\"every\" leaves the title with the day it repeats on")
        assert(everyMonday?.repeats == .weekly(every: 1, weekdays: [2]) && everyMonday?.due?.day == 9,
               "Every Monday starts on the coming Monday and repeats on Mondays")
        let everyWeekday = ReminderPlanner.parseDraft("Standup every weekday", now: eventNow, calendar: quickCal)
        assert(everyWeekday?.repeats == .weekly(every: 1, weekdays: [2, 3, 4, 5, 6]),
               "Every weekday is Monday to Friday")
        assert(everyWeekday?.due?.day == 9, "A weekday run said on a Saturday starts on Monday")
        let weekdaysAtNine = ReminderPlanner.parseDraft("Standup weekdays 9am", now: eventNow, calendar: quickCal)
        assert(weekdaysAtNine?.title == "Standup" && weekdaysAtNine?.due?.hour == 9
               && weekdaysAtNine?.due?.day == 9 && weekdaysAtNine?.repeats?.title == "Every weekday",
               "\"weekdays\" alone is the repeat, and it starts on the next weekday")
        let daily = ReminderPlanner.parseDraft("Gym every day", now: eventNow, calendar: quickCal)
        assert(daily?.repeats == .daily(1) && daily?.due?.day == 7, "Every day starts today")
        let monthly = ReminderPlanner.parseDraft("Rent every month", now: eventNow, calendar: quickCal)
        assert(monthly?.repeats == .monthly(1), "Every month is monthly, from today")
        let everySpan = ReminderPlanner.parseDraft("Standup every monday to friday", now: eventNow, calendar: quickCal)
        assert(everySpan?.repeats == .weekly(every: 1, weekdays: [2, 3, 4, 5, 6]),
               "\"every monday to friday\" repeats on weekdays rather than becoming five days of one event")
        let everyOtherWeek = ReminderPlanner.parseDraft("Standup every 2 weeks", now: eventNow, calendar: quickCal)
        assert(everyOtherWeek?.repeats == .weekly(every: 2, weekdays: [])
               && everyOtherWeek?.repeats?.title == "Every 2 weeks", "An interval is read, not dropped")
        let everyMondayEvent = CalendarPlanner.draft(from: "Standup every monday", now: eventNow, calendar: quickCal)!
        assert(CalendarPlanner.draftLabel(everyMondayEvent, now: eventNow, calendar: quickCal)
               .hasPrefix("Every Monday ·"), "The badge says how often before it says when")
        let listWithoutEvery = ReminderPlanner.parseDraft("Lunch monday, wednesday and friday", now: eventNow, calendar: quickCal)
        assert(listWithoutEvery?.due == nil && listWithoutEvery?.repeats == nil
               && listWithoutEvery?.title == "Lunch monday, wednesday and friday",
               "A list of days with no \"every\" is refused whole rather than half-read")
        // 19. Screenshots: which files count, when they were taken, and where they live.
        let home = URL(fileURLWithPath: "/Users/xn", isDirectory: true)
        assert(ScreenshotRules.folder(home: home, configured: "~/Screenshots").path == "/Users/xn/Screenshots",
               "A tilde path in the screencapture preference is expanded, not taken literally")
        assert(ScreenshotRules.folder(home: home, configured: nil).lastPathComponent == "Desktop",
               "With no preference, macOS saves to the Desktop")
        assert(ScreenshotRules.folder(home: home, configured: "  ").lastPathComponent == "Desktop")
        assert(ScreenshotRules.folder(home: home, configured: "/Volumes/USB/Shots").path == "/Volumes/USB/Shots")
        assert(ScreenshotRules.isScreenshot("Screenshot 2026-11-08 at 4.29.18 PM.png"))
        assert(ScreenshotRules.isScreenshot("Screen Shot 2020-01-02 at 3.04.05 PM.png"))
        assert(ScreenshotRules.isScreenshot("LWScreenShot 2026-08-30 at 2.01.26 AM.png"),
               "Another tool's screenshot counts as one")
        assert(!ScreenshotRules.isScreenshot("Screen Recording 2026-08-01 at 10.04.30 PM.mov"),
               "A recording is not a screenshot")
        assert(!ScreenshotRules.isScreenshot("Screenshot notes.txt"), "A text file is not a screenshot")
        assert(!ScreenshotRules.isScreenshot("IMG_1234.png"), "A picture with no name signal is left alone")
        let fallback = quickCal.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 3, minute: 4, second: 5))!
        let fromTwelveHour = ScreenshotRules.took("Screenshot 2026-11-08 at 4.29.18 PM.png", created: fallback, calendar: quickCal)
        assert(quickCal.component(.hour, from: fromTwelveHour) == 16
               && quickCal.component(.minute, from: fromTwelveHour) == 29
               && quickCal.component(.day, from: fromTwelveHour) == 8,
               "The name carries the moment, and PM is not the morning")
        let shotMorning = ScreenshotRules.took("Screenshot 2026-07-31 at 10.17.01 AM.png", created: fallback, calendar: quickCal)
        assert(quickCal.component(.hour, from: shotMorning) == 10, "AM stays in the morning")
        let shotFlat = ScreenshotRules.took("Screenshot 2026-11-08 at 16.29.18.png", created: fallback, calendar: quickCal)
        assert(quickCal.component(.hour, from: shotFlat) == 16, "A 24-hour name needs no meridiem")
        let renamed = ScreenshotRules.took("Screenshot of the bug.png", created: fallback, calendar: quickCal)
        assert(renamed == fallback, "A renamed file falls back to when it landed")
        let many = (0..<30).map { index in
            ScreenshotItem(id: "\(index)", url: URL(fileURLWithPath: "/tmp/\(index).png"),
                           taken: quickNow.addingTimeInterval(TimeInterval(-index * 60)),
                           width: 10, height: 10, bytes: 10)
        }
        assert(ScreenshotRules.recent(many).count == ScreenshotRules.limit, "The list is capped")
        assert(ScreenshotRules.recent(many).first?.id == "0", "Newest first")
        let todayMidnight = quickCal.startOfDay(for: quickNow)
        let sample = [
            ScreenshotItem(id: "a", url: URL(fileURLWithPath: "/tmp/a.png"),
                           taken: todayMidnight.addingTimeInterval(60), width: 1, height: 1, bytes: 1),
            ScreenshotItem(id: "b", url: URL(fileURLWithPath: "/tmp/b.png"),
                           taken: todayMidnight.addingTimeInterval(-60), width: 1, height: 1, bytes: 1)
        ]
        assert(ScreenshotRules.todayCount(sample, now: quickNow, calendar: quickCal) == 1,
               "Only what was taken since midnight counts as today")
        assert(ScreenshotRules.stamp(many[0].taken, now: quickNow, calendar: quickCal).hasPrefix("Today "))
        assert(ScreenshotRules.stamp(quickNow.addingTimeInterval(-86_400), now: quickNow, calendar: quickCal).hasPrefix("Yesterday"))
        assert(ScreenshotRules.stamp(quickNow.addingTimeInterval(-3 * 86_400), now: quickNow, calendar: quickCal).count > 4,
               "Older than a week says the date")
        assert(ScreenshotRules.dimsText(width: 2560, height: 1600) == "2560×1600")
        assert(ScreenshotRules.dimsText(width: 0, height: 0).isEmpty)
        assert(ScreenshotRules.sizeText(1_923_052).hasSuffix("MB"), "A screenshot reads in megabytes")
        print("PASS: this weekend, end of month, 12th of December, bare hours, durations and repeats")
        print("PASS: keyboard navigation, calendar day agenda, and focus task binding/breaks")
        print("PASS: weather unit/wind helpers, smart peek priority, awake badges, and shelf archive rules")
        print("PASS: onboarding is shown once, What's New once per version, and paging stays in range")
        print("PASS: a click-opened panel honours the closing delay; only the menu path keeps a hold")
        print("PASS: reminder ordering, overdue count, due labels and completed filtering")
        print("PASS: calendar ordering, focused event, compact badges, relative wording, all-day handling, duplicate invites and configurable meeting alerts")
        print("PASS: media parsing and artwork identity")
        print("PASS: hover hysteresis, delayed open/close, interaction holds, explicit-close suppression, click-only mode, timer pause/resume, sleep and persistence")
    }

    /// The app's single clock: five cadences, one timer, and nothing owed while the display sleeps.
    static func tickSchedule() {
        func ran(_ due: [TickSchedule.Job], _ job: TickSchedule.Job) -> Bool { due.contains(job) }

        // The first tick owes everything: nothing has run yet.
        var schedule = TickSchedule()
        let first = schedule.due(0)
        assert(Set(first) == Set(TickSchedule.Job.allCases), "A fresh clock runs every job once")

        // A job waits its own interval, and no longer.
        assert(schedule.due(0.5).isEmpty, "Half a second into the cadence nothing is due")
        assert(ran(schedule.due(1.0), .session), "The session ticks every second")
        assert(schedule.due(1.4).isEmpty, "1.5s is the watchdog's own cadence, not the session's")
        assert(ran(schedule.due(1.5), .hud), "The media-key watchdog runs every 1.5s")
        assert(!ran(schedule.due(1.5), .clipboard), "The clipboard waits its own second, not the watchdog's 1.5s")
        assert(ran(schedule.due(2.0), .clipboard), "The clipboard runs every second")

        // Thirty seconds of one-second ticks owe Bluetooth exactly once, and weather not at all.
        var ticking = TickSchedule()
        _ = ticking.due(0)
        var bluetoothRuns = 0, weatherRuns = 0
        for step in 1...30 {
            let due = ticking.due(Double(step))
            if ran(due, .bluetooth) { bluetoothRuns += 1 }
            if ran(due, .weather) { weatherRuns += 1 }
            assert(Set(due).count == due.count, "A tick never returns the same job twice")
        }
        assert(bluetoothRuns == 1, "Bluetooth is owed once in thirty seconds, got \(bluetoothRuns)")
        assert(weatherRuns == 0, "Weather is a twenty-minute job")

        // Twenty minutes: weather runs on the minute it is owed, not before.
        var slow = TickSchedule()
        _ = slow.due(0)
        assert(!ran(slow.due(1200 - 1), .weather), "Weather is not due a second early")
        assert(ran(slow.due(1200), .weather), "Weather is due at twenty minutes")

        // A job that missed many intervals while the machine was busy runs once, not once per interval.
        var late = TickSchedule()
        _ = late.due(0)
        let afterGap = late.due(90)
        assert(ran(afterGap, .bluetooth), "Bluetooth, ninety seconds late, still runs")
        assert(ran(afterGap, .weather) == false, "Weather is not due at ninety seconds")
        assert(late.due(90.5).isEmpty, "A late job is not compounded into a burst")

        // Sleeping owes nothing; waking owes everything once, however long the display was away.
        var sleeping = TickSchedule()
        _ = sleeping.due(0)
        sleeping.sleep()
        for hour in 1...6 {
            assert(sleeping.due(Double(hour) * 3600).isEmpty, "Nothing is due while the display sleeps")
        }
        assert(sleeping.asleep, "The clock knows it is parked")
        sleeping.wake(at: 6 * 3600)
        assert(!sleeping.asleep)
        let onWake = sleeping.due(6 * 3600 + 0.1)
        assert(Set(onWake) == Set(TickSchedule.Job.allCases), "Waking owes every job exactly once")
        assert(sleeping.due(6 * 3600 + 0.2).isEmpty, "And only once: the wake pass does not repeat")

        // A callback a hair early must not cost a whole extra second.
        var jittery = TickSchedule()
        _ = jittery.due(0)
        assert(ran(jittery.due(1.0 - TickSchedule.tolerance / 2), .session), "A tick inside the tolerance still counts")

        // The base rate and the cadences agree, or the clock cannot keep its promises.
        assert(TickSchedule.interval(.session) == 1)
        assert(TickSchedule.interval(.hud) > TickSchedule.interval(.session))
        assert(TickSchedule.interval(.bluetooth) == 30)
        assert(TickSchedule.interval(.weather) == 1200)

        // SystemTelemetry rate formatting, app memory, disk capacity, and rolling sparkline buffers
        assert(SystemTelemetry.formatRate(0) == "0 KB/s")
        assert(SystemTelemetry.formatRate(512 * 1024) == "512 KB/s")
        assert(SystemTelemetry.formatRate(UInt64(2.5 * 1024 * 1024)) == "2.5 MB/s")
        assert(SystemTelemetry.formatAppMemory(450 * 1_048_576) == "450 MB")
        assert(SystemTelemetry.formatAppMemory(UInt64(1.6 * 1_073_741_824)) == "1.6 GB")
        let telemetry = SystemTelemetry()
        assert(telemetry.cpuHistory.count == 24)
        assert(telemetry.gpuHistory.count == 24)
        assert(telemetry.netHistory.count == 24)
        assert(telemetry.memoryPercent > 0 && telemetry.memoryPercent <= 100)
        assert(telemetry.diskTotalGB > 0)
        assert(!telemetry.topRAMApps.isEmpty)

        // Clipboard quick-paste keyboard shortcuts & global shortcut spec
        assert(GlobalShortcutSpec.optionV.opensClipboard)
        assert(GlobalShortcutSpec.commandShiftV.opensClipboard)
        assert(!GlobalShortcutSpec.optionSpace.opensClipboard)
        assert(KeyboardNavigation.action(characters: "2", command: false, option: false, editingText: false,
                                         currentTab: IslandTab.clipboard.rawValue, displayTabs: [0, 8]) == .quickPasteClipboard(1))
        assert(KeyboardNavigation.action(characters: "3", command: false, option: true, editingText: true,
                                         currentTab: IslandTab.clipboard.rawValue, displayTabs: [0, 8]) == .quickPasteClipboard(2))
        assert(KeyboardNavigation.action(characters: "2", command: false, option: false, editingText: true,
                                         currentTab: IslandTab.clipboard.rawValue, displayTabs: [0, 8]) == nil)

        // FocusSession adjustMinutes, FocusDailyStats, SystemSpikeWatch, and PeekPlanner calendarUrgent
        var session = FocusSession(duration: 25 * 60, remaining: 25 * 60)
        session.adjustMinutes(by: 5)
        assert(session.duration == 30 * 60 && session.remaining == 30 * 60)
        session.adjustMinutes(by: -10)
        assert(session.duration == 20 * 60 && session.remaining == 20 * 60)
        let nowDate = Date(timeIntervalSince1970: 1_700_000_000)
        var daily = FocusDailyStats.current(from: nil, now: nowDate)
        assert(daily.sessions == 0 && daily.minutes == 0)
        daily = daily.recordingSession(minutes: 25, now: nowDate)
        daily = daily.recordingSession(minutes: 50, now: nowDate)
        assert(daily.sessions == 2 && daily.minutes == 75)
        let nextDay = nowDate.addingTimeInterval(86_400 * 2)
        let rolled = FocusDailyStats.current(from: daily, now: nextDay)
        assert(rolled.sessions == 0 && rolled.minutes == 0, "FocusDailyStats resets on a new day")

        var spike = SystemSpikeWatch()
        for step in 1..<SystemSpikeWatch.requiredTicks {
            assert(spike.update(cpuPercent: 95, tempC: 60, topApp: "Xcode", now: nowDate.addingTimeInterval(Double(step))) == nil)
        }
        let alert = spike.update(cpuPercent: 95, tempC: 60, topApp: "Xcode (95%)", now: nowDate.addingTimeInterval(20))
        assert(alert == .highCPU(percent: 95, topApp: "Xcode (95%)"))
        // Cooldown prevents immediate repeat
        for step in 21...40 {
            assert(spike.update(cpuPercent: 95, tempC: 60, topApp: "Xcode", now: nowDate.addingTimeInterval(Double(step))) == nil)
        }
        assert(PeekPlanner.kind(playing: true, hasPlayer: true, hasDownloads: false,
                                hasFocusActivity: false, hasCalendarPeek: true,
                                calendarUrgent: true, isWatching: false) == .calendar,
               "Urgent calendar event outranks music in PeekPlanner")

        // Reminder priority badges, priority ordering, list filters, and DownloadRules.isArchiveName
        let rLow = ReminderSnapshot(id: "r1", title: "Zebra", due: nil, listName: "Personal", priority: 9)
        let rHigh = ReminderSnapshot(id: "r2", title: "Alpha", due: nil, listName: "Work", priority: 1)
        let rMed = ReminderSnapshot(id: "r3", title: "Beta", due: nowDate, listName: "Work", priority: 5)
        assert(rHigh.priorityBadge == "!!!" && rHigh.isHighPriority)
        assert(rMed.priorityBadge == "!!" && !rMed.isHighPriority)
        assert(rLow.priorityBadge == "!" && !rLow.isHighPriority)
        let orderedReminders = ReminderPlanner.upcoming([rLow, rHigh, rMed], now: nowDate, limit: 3)
        assert(orderedReminders.map(\.id) == ["r3", "r2", "r1"],
               "Today's task leads, followed by higher-priority undated task before lower-priority")
        assert(ReminderPlanner.availableLists([rLow, rHigh, rMed]) == ["Work", "Personal"])
        assert(ReminderPlanner.filtered([rLow, rHigh, rMed], by: .due, now: nowDate).map(\.id) == ["r3"])
        assert(ReminderPlanner.filtered([rLow, rHigh, rMed], by: .list("Work"), now: nowDate).map(\.id) == ["r2", "r3"])

        assert(DownloadRules.isArchiveName("Release-v1.2.zip"))
        assert(DownloadRules.isArchiveName("source.tar.gz"))
        assert(DownloadRules.isArchiveName("bundle.tgz"))
        assert(!DownloadRules.isArchiveName("Installer.dmg"))
        assert(!DownloadRules.isArchiveName(".zip"))

        // Calendar focus block duration & summary text
        let upcomingMeeting = CalendarEventSnapshot(
            id: "m1", title: "Architecture sync",
            start: nowDate.addingTimeInterval(600),
            end: nowDate.addingTimeInterval(600 + 45 * 60),
            location: "Room 4", calendarName: "Work"
        )
        assert(CalendarPlanner.focusMinutes(for: upcomingMeeting, now: nowDate) == 45,
               "Upcoming timed event uses its full duration in minutes")
        let runningMeeting = CalendarEventSnapshot(
            id: "m2", title: "Live review",
            start: nowDate.addingTimeInterval(-10 * 60),
            end: nowDate.addingTimeInterval(20 * 60)
        )
        assert(CalendarPlanner.focusMinutes(for: runningMeeting, now: nowDate) == 20,
               "Running timed event uses its remaining minutes")
        assert(CalendarPlanner.summaryText(for: upcomingMeeting).contains("Architecture sync") && CalendarPlanner.summaryText(for: upcomingMeeting).contains("Room 4"))

        // Weather saved cities quick-switcher
        let tokyo = WeatherCity(name: "Tokyo", country: "Japan", admin1: nil, latitude: 35.6895, longitude: 139.69171)
        let london = WeatherCity(name: "London", country: "UK", admin1: nil, latitude: 51.5074, longitude: -0.1278)
        var cities = WeatherPlanner.insertingCity(.singapore, into: [])
        cities = WeatherPlanner.insertingCity(tokyo, into: cities)
        cities = WeatherPlanner.insertingCity(london, into: cities)
        assert(cities.map(\.name) == ["London", "Tokyo", "Singapore"])
        assert(WeatherPlanner.nextCity(after: london, in: cities) == tokyo)
        assert(WeatherPlanner.nextCity(after: .singapore, in: cities) == london)
        cities = WeatherPlanner.removingCity(tokyo, from: cities, keeping: london)
        assert(cities.map(\.name) == ["London", "Singapore"])
    }
}

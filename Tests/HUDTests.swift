import AppKit
import SwiftUI

/// The overlay: how a key event is read, which events the tap swallows, and what
/// each card reports. No window is created and no key is pressed.
@main
struct HUDTests {
    static func main() {
        decoding()
        swallowing()
        displaySelection()
        cards()
        testTapRevival()
        print("PASS: HUD — key decoding, press/release swallowing, display selection, card symbols, warnings, durations and tap revival")
    }

    // MARK: - NX_SYSDEFINED decoding

    static func data1(_ action: MediaKeyAction, down: Bool) -> Int {
        (action.rawValue << 16) | ((down ? 0xa : 0xb) << 8)
    }

    static func decoding() {
        for action in [MediaKeyAction.volumeUp, .volumeDown, .brightnessUp, .brightnessDown, .mute] {
            let down = MediaKeyDecoder.press(data1: data1(action, down: true))
            assert(down?.action == action && down?.down == true, "\(action) decodes as a press")
            let up = MediaKeyDecoder.press(data1: data1(action, down: false))
            assert(up?.action == action && up?.down == false, "\(action) decodes as a release")
        }
        assert(MediaKeyDecoder.press(data1: 42 << 16 | 0xa00) == nil,
               "A key Island has no action for is ignored, not guessed at")
        // Code 0 is a real action (volume up), so an empty field reads as a
        // release of it rather than as "nothing".
        assert(MediaKeyDecoder.press(data1: 0)?.action == .volumeUp
               && MediaKeyDecoder.press(data1: 0)?.down == false)
        print("PASS: every key Island handles decodes, and an unknown key code decodes to nothing")
    }

    // MARK: - What the tap swallows

    static func swallowing() {
        var tracker = MediaKeyTracker()
        var handled = true

        let press = tracker.press(.volumeUp, down: true) { _ in handled }
        assert(press, "A press Island handled is consumed, so macOS draws no bezel")
        assert(tracker.held == [.volumeUp])

        let release = tracker.press(.volumeUp, down: false) { _ in handled }
        assert(release, "Its release is consumed too — macOS 26 can draw the bezel from the release")
        assert(tracker.held.isEmpty, "The mark is cleared once the release is consumed")

        assert(!tracker.press(.volumeUp, down: false) { _ in handled },
               "A second release is passed through, not swallowed")

        handled = false
        assert(!tracker.press(.volumeDown, down: true) { _ in handled },
               "A press Island cannot act on is passed to macOS")
        assert(tracker.held.isEmpty, "An unhandled press leaves no mark")
        assert(!tracker.press(.volumeDown, down: false) { _ in handled },
               "Its release is passed through as well")

        // A key held down repeats presses; each one is handled on its own.
        handled = true
        assert(tracker.press(.brightnessUp, down: true) { _ in handled })
        assert(tracker.press(.brightnessUp, down: true) { _ in handled }, "A repeat press is still handled")
        assert(tracker.held == [.brightnessUp])

        tracker.reset()
        assert(tracker.held.isEmpty && !tracker.press(.brightnessUp, down: false) { _ in handled },
               "Stopping the tap forgets held keys, so their releases pass through")
        print("PASS: handled presses and their releases are swallowed once; everything else passes through")
    }

    // MARK: - Built-in display selection

    static func displaySelection() {
        assert(BrightnessDisplay.target(online: [10, 20], main: 10, isBuiltin: { $0 == 20 }) == 20,
               "When an external monitor is primary, brightness still targets the built-in display")
        assert(BrightnessDisplay.target(online: [10, 20], main: 10, isBuiltin: { _ in false }) == 10,
               "When no display reports built-in, fall back to the main display")
        assert(BrightnessDisplay.target(online: [], main: 10, isBuiltin: { _ in true }) == 10,
               "An empty online list falls back to the main display")
        print("PASS: brightness display selection prefers the built-in panel even when an external display is primary")
    }

    // MARK: - Cards

    static func cards() {
        // Volume: the speaker ladder, mute, and the zero-volume case.
        assert(HUDKind.volume(0, muted: false).symbol == "speaker.slash.fill",
               "Zero volume shows the slashed speaker")
        assert(HUDKind.volume(0, muted: false).valueLabel == "0%",
               "…while the label still says 0%, because the level is a fact and mute is a choice")
        assert(HUDKind.volume(50, muted: true).level == 0 && HUDKind.volume(50, muted: true).valueLabel == "Muted",
               "Muting empties the bar and says so")
        assert(HUDKind.volume(33, muted: false).symbol == "speaker.wave.1.fill")
        assert(HUDKind.volume(34, muted: false).symbol == "speaker.wave.2.fill")
        assert(HUDKind.volume(66, muted: false).symbol == "speaker.wave.2.fill")
        assert(HUDKind.volume(67, muted: false).symbol == "speaker.wave.3.fill")

        assert(HUDKind.brightness(49).symbol == "sun.min.fill" && HUDKind.brightness(50).symbol == "sun.max.fill")

        // Battery: buckets, charging, and the low-battery card.
        assert(HUDKind.battery(10, charging: false).symbol == "battery.0percent")
        assert(HUDKind.battery(25, charging: false).symbol == "battery.25percent")
        assert(HUDKind.battery(50, charging: false).symbol == "battery.50percent")
        assert(HUDKind.battery(75, charging: false).symbol == "battery.75percent")
        assert(HUDKind.battery(76, charging: false).symbol == "battery.100percent")
        assert(HUDKind.battery(4, charging: true).symbol == "battery.100percent.bolt",
               "Plugging in shows the charging glyph, not the level")
        assert(HUDKind.battery(5, charging: false).warningColor == .red,
               "Ten percent or below is red")
        assert(HUDKind.battery(11, charging: false).warningColor == .orange)
        assert(HUDKind.battery(20, charging: false).warningColor == .orange)
        assert(HUDKind.battery(21, charging: false).warningColor == nil)
        assert(HUDKind.battery(5, charging: true).warningColor == nil,
               "Charging at five percent is not a warning")
        assert(HUDKind.batteryLow(8).warningColor == .red && HUDKind.batteryLow(19).warningColor == .orange)

        // Durations: warnings stay up longest, key-driven cards flash by.
        assert(HUDKind.volume(50, muted: false).displayDuration == 1.15)
        assert(HUDKind.battery(50, charging: false).displayDuration == 2.4)
        assert(HUDKind.batteryLow(9).displayDuration == 2.8)

        // Labels: the battery card says what the glyph cannot.
        assert(HUDKind.battery(100, charging: true).accessibilityLabel == "Battery full, charging")
        assert(HUDKind.battery(42, charging: false).accessibilityLabel == "Battery 42%, on battery")
        assert(HUDKind.message(title: "AirPods Pro", detail: "Connected · 77%", symbol: "airpodspro")
            .accessibilityLabel == "AirPods Pro, Connected · 77%")
        assert(HUDKind.message(title: "AirPods Pro", detail: "", symbol: "airpodspro")
            .accessibilityLabel == "AirPods Pro")
        assert(!HUDKind.message(title: "x", detail: "", symbol: "y").showsBar,
               "A message card has no level bar")
        print("PASS: card symbols, warning colours, durations and spoken labels")
    }

    static func testTapRevival() {
        // A live tap needs nothing.
        assert(MediaKeyTapHealth.action(configured: true, trusted: true, running: true, enabled: true) == .leave)
        // The port exists but the tap was switched off by the system: this is the state that made
        // volume and brightness keys pass straight through until Island was restarted.
        assert(MediaKeyTapHealth.action(configured: true, trusted: true, running: true, enabled: false) == .revive)
        // A tap that was never built is started, not repaired — the difference is what keeps the
        // diagnostics counter honest at launch.
        assert(MediaKeyTapHealth.action(configured: true, trusted: true, running: false, enabled: false) == .start)
        assert(MediaKeyTapHealth.action(configured: true, trusted: true, running: false, enabled: true) == .start)
        // Never fight the user's choice, and never build a tap that the system will refuse.
        assert(MediaKeyTapHealth.action(configured: false, trusted: true, running: true, enabled: false) == .leave)
        assert(MediaKeyTapHealth.action(configured: true, trusted: false, running: false, enabled: false) == .leave)
        print("PASS: a tap the system disabled is revived, a missing tap is started, a disabled preference is respected")
    }
}

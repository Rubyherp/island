import Foundation

/// The Diagnostics pane's words: one status per state the tap can be in, honest ages, and a report
/// with no optional asides in it.
@main
struct DiagnosticsTests {
    static func now(_ offset: TimeInterval = 0) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + offset) }

    static func main() {
        let at = now()

        // A tap has five states and each one needs its own word, in the order they are checked.
        var tap = TapDiagnosis()
        assert(DiagnosticsRules.tapStatus(tap) == "Off", "A disabled feature is off, not broken")
        assert(DiagnosticsRules.tapDetail(tap, now: at).contains("Turn on Volume and brightness keys"))

        tap.configured = true
        assert(DiagnosticsRules.tapStatus(tap) == "No permission")
        assert(DiagnosticsRules.tapDetail(tap, now: at).contains("Accessibility access is missing"))

        tap.trusted = true
        assert(DiagnosticsRules.tapStatus(tap) == "Not installed")
        assert(DiagnosticsRules.tapDetail(tap, now: at).contains("not installed"))

        tap.running = true
        assert(DiagnosticsRules.tapStatus(tap) == "Interrupted", "A port that exists but is disabled is interrupted")
        assert(DiagnosticsRules.tapDetail(tap, now: at).contains("switched the tap off"))

        tap.enabled = true
        assert(DiagnosticsRules.tapStatus(tap) == "Listening")
        assert(DiagnosticsRules.tapDetail(tap, now: at) == "No interruptions since launch.")
        print("PASS: the tap reads off, no permission, not installed, interrupted or listening — in that order")

        // A revived tap says how often, in words, and never claims a revival it did not have.
        tap.revivals = 1
        tap.lastRevival = at.addingTimeInterval(-125)
        tap.lastKey = at.addingTimeInterval(-9)
        let revived = DiagnosticsRules.tapDetail(tap, now: at)
        assert(revived.contains("off once"), "One revival reads as once: \(revived)")
        assert(revived.contains("Last revival 2m ago"), "The revival's age is minutes: \(revived)")
        assert(revived.contains("Last key seen 9s ago"), "A recent key reads in seconds: \(revived)")
        tap.revivals = 2
        assert(DiagnosticsRules.tapDetail(tap, now: at).contains("off twice"))
        tap.revivals = 5
        assert(DiagnosticsRules.tapDetail(tap, now: at).contains("off 5 times"))
        print("PASS: revivals are counted in words and both ages are reported")

        // The count never reads "0 times".
        assert(DiagnosticsRules.interruptions(0) == "Never")
        assert(DiagnosticsRules.interruptions(1) == "once")
        assert(DiagnosticsRules.interruptions(4) == "4 times")

        // Ages keep the unit that reads best; "0m ago" is worse than "12s ago".
        assert(DiagnosticsRules.ago(at, now: at) == "just now")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(-0.4), now: at) == "just now")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(-12), now: at) == "12s ago")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(-59.9), now: at) == "59s ago")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(-90), now: at) == "1m ago")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(-7200), now: at) == "2h ago")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(-90000), now: at) == "1d ago")
        assert(DiagnosticsRules.ago(at.addingTimeInterval(30), now: at) == "just now", "A clock that went backwards is not a negative age")
        print("PASS: ages keep the unit that reads best, and a future date never prints a negative age")

        // The last overlay is either named with its display, or honestly absent.
        assert(DiagnosticsRules.hudStatus(nil) == "Never shown")
        assert(DiagnosticsRules.hudDetail(nil, now: at).contains("No overlay has been drawn"))
        let hud = HUDDiagnosis(label: "Volume 40%", at: at.addingTimeInterval(-4), screen: "Built-in Retina Display")
        assert(DiagnosticsRules.hudStatus(hud) == "Volume 40%")
        assert(DiagnosticsRules.hudDetail(hud, now: at) == "Drawn 4s ago on Built-in Retina Display.")
        print("PASS: the overlay row names the last overlay and its display, or says none was drawn")

        // The copied report is the whole answer: no optional wrappers, no empty halves, fixed order.
        var snapshot = DiagnosticsSnapshot(identity: "1.13.4 (23) · cf25a4d", system: "26.6.2",
                                           display: "Built-in Retina Display — 1512 × 982 at 2×",
                                           screenPreference: "automatic",
                                           tap: tap, hud: hud, services: ["Clipboard history: off"],
                                           now: at)
        let report = DiagnosticsRules.report(snapshot)
        assert(report.hasPrefix("Island 1.13.4 (23) · cf25a4d"), "The build is the first line")
        assert(report.contains("macOS 26.6.2"))
        assert(report.contains("Media keys: Listening"))
        assert(report.contains("Overlay: Volume 40% — 4s ago on Built-in Retina Display"))
        assert(report.contains("Tap revivals: 5"))
        assert(report.contains("Clipboard history: off"))
        assert(!report.contains("Optional("), "No optional wrapper may reach the pasteboard")
        assert(!report.contains("nil"), "A missing value reads as words, not as nil")
        assert(report.split(separator: "\n").count == 7, "Six facts and the services line: \(report)")
        print("PASS: the copied report is plain lines in a fixed order with no optional in it")

        // A build that never drew an overlay still produces a complete report, and no revivals line
        // appears when there were none.
        snapshot.tap.revivals = 0
        snapshot.tap.lastRevival = nil
        snapshot.hud = nil
        let plain = DiagnosticsRules.report(snapshot)
        assert(plain.contains("Overlay: never shown since launch"))
        assert(!plain.contains("Tap revivals"), "A feature that never failed says nothing about failures")
        assert(!plain.contains("Optional(") && !plain.contains("nil"))
        print("PASS: a fresh install reports a complete picture without inventing a revival")
    }
}

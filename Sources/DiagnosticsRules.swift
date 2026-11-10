import Foundation

/// The media-key tap as the watchdog last saw it.
///
/// `running` and `enabled` are separate on purpose: a `CFMachPort` can exist while macOS has
/// disabled the tap, and a disabled tap delivers nothing. A bug report that says only "running"
/// cannot tell those two apart, which is exactly how the overlay once went quiet until restart.
struct TapDiagnosis: Equatable {
    var configured = false
    var trusted = false
    var running = false
    var enabled = false
    var revivals = 0
    var lastRevival: Date?
    var lastKey: Date?
}

/// The last overlay Island drew, kept so a report can say "it did fire, on that display".
struct HUDDiagnosis: Equatable {
    var label: String
    var at: Date
    var screen: String
}

/// Live state written by the app and read by Settings. Not published: the pane polls once a
/// second, which is also how it notices Accessibility being granted outside the app.
final class Diagnostics {
    static let shared = Diagnostics()
    var tap = TapDiagnosis()
    var hud: HUDDiagnosis?

    func noteKey() { tap.lastKey = Date() }

    func noteRevival() {
        tap.revivals += 1
        tap.lastRevival = Date()
    }
}

/// Everything the Diagnostics pane and its copied report need, gathered in one value so the
/// wording can be asserted without a running app.
struct DiagnosticsSnapshot {
    var identity: String
    var system: String
    var display: String
    var screenPreference: String
    var tap: TapDiagnosis
    var hud: HUDDiagnosis?
    var services: [String]
    var now: Date
}

enum DiagnosticsRules {
    /// One word for the state of the media-key tap, in the order the checks have to happen.
    static func tapStatus(_ tap: TapDiagnosis) -> String {
        guard tap.configured else { return "Off" }
        guard tap.trusted else { return "No permission" }
        guard tap.running else { return "Not installed" }
        return tap.enabled ? "Listening" : "Interrupted"
    }

    /// The sentence under that word: what it means and, when something is wrong, what fixes it.
    static func tapDetail(_ tap: TapDiagnosis, now: Date) -> String {
        guard tap.configured else {
            return "Turn on Volume and brightness keys under General to let Island draw these overlays instead of macOS."
        }
        guard tap.trusted else {
            return "Accessibility access is missing, so a volume or brightness key cannot be seen. Grant it, then press a key."
        }
        guard tap.running else {
            return "The event tap is not installed. Island builds a new one on its next pass."
        }
        guard tap.enabled else {
            return "macOS switched the tap off. Island revives it within two seconds; a key pressed now may do nothing."
        }
        var line = tap.revivals == 0
            ? "No interruptions since launch."
            : "macOS switched the tap off \(times(tap.revivals)) and Island revived it."
        if let last = tap.lastRevival { line += " Last revival \(ago(last, now: now))." }
        if let key = tap.lastKey { line += " Last key seen \(ago(key, now: now))." }
        return line
    }

    static func hudStatus(_ hud: HUDDiagnosis?) -> String {
        hud?.label ?? "Never shown"
    }

    static func hudDetail(_ hud: HUDDiagnosis?, now: Date) -> String {
        guard let hud else {
            return "No overlay has been drawn since launch. Press a volume key to test it."
        }
        return "Drawn \(ago(hud.at, now: now)) on \(hud.screen)."
    }

    /// The paste-ready block. Fixed keys in a fixed order, so two reports can be compared by eye.
    static func report(_ snapshot: DiagnosticsSnapshot) -> String {
        var lines: [String] = []
        lines.append("Island \(snapshot.identity)")
        lines.append("macOS \(snapshot.system)")
        lines.append("Display: \(snapshot.display) (\(snapshot.screenPreference))")
        lines.append("Media keys: \(tapStatus(snapshot.tap)) — \(tapDetail(snapshot.tap, now: snapshot.now))")
        if let hud = snapshot.hud {
            lines.append("Overlay: \(hud.label) — \(ago(hud.at, now: snapshot.now)) on \(hud.screen)")
        } else {
            lines.append("Overlay: never shown since launch")
        }
        if snapshot.tap.revivals > 0 {
            lines.append("Tap revivals: \(snapshot.tap.revivals)")
        }
        for service in snapshot.services { lines.append(service) }
        return lines.joined(separator: "\n")
    }

    /// Short, human ages. Seconds past a minute, minutes past an hour, hours past a day: a report
    /// that says "0m ago" is worse than one that says "12s ago".
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 1 { return "just now" }
        if seconds < 60 { return "\(Int(seconds))s ago" }
        if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h ago" }
        return "\(Int(seconds / 86400))d ago"
    }

    /// The Interruptions row: a count that never reads "0 times".
    static func interruptions(_ count: Int) -> String {
        count == 0 ? "Never" : times(count)
    }

    static func times(_ count: Int) -> String {
        switch count {
        case 1: return "once"
        case 2: return "twice"
        default: return "\(count) times"
        }
    }
}

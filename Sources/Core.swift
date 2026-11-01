import Foundation

enum IslandPresentation: Int { case compact, preview, full }

/// macOS moves volume and brightness in sixteen equal steps. Snapping to that grid keeps key
/// presses predictable: a step never overshoots the ends and never drifts off the grid after
/// Island writes a value the system did not choose.
enum HUDStep {
    static let unit = 100.0 / 16
    static func step(_ percent: Double, up: Bool) -> Double {
        let current = (min(100, max(0, percent)) / unit).rounded()
        let target = min(16, max(0, current + (up ? 1 : -1)))
        return ((target * unit) * 100).rounded() / 100
    }
}

/// Expansion feedback is reserved for the full panel: hovering through the preview stays silent,
/// so passing the pointer over the notch on the way somewhere else never buzzes.
enum ExpansionFeedback {
    static func taps(previous: IslandPresentation, next: IslandPresentation) -> Bool {
        next == .full || previous == .full
    }
}

enum QuickControl: String, CaseIterable, Identifiable {
    case volume, output, focus, awake, notes, shortcuts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .volume: return "Volume"
        case .output: return "Sound output"
        case .focus: return "Focus timer"
        case .awake: return "Keep Awake"
        case .notes: return "Quick note"
        case .shortcuts: return "Apple Shortcut"
        }
    }
    static func normalizedOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return (values + allCases.map(\.rawValue)).filter { QuickControl(rawValue: $0) != nil && seen.insert($0).inserted }
    }
}

struct FocusPreset: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var minutes: Int
    static func defaults(focusMinutes: Int) -> [FocusPreset] {
        [FocusPreset(id: "break", name: "Break", minutes: 5),
         FocusPreset(id: "focus", name: "Focus", minutes: focusMinutes),
         FocusPreset(id: "deep", name: "Deep work", minutes: 50)]
    }
    var validated: FocusPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return FocusPreset(id: id, name: trimmed.isEmpty ? "Focus" : String(trimmed.prefix(18)), minutes: min(180, max(1, minutes)))
    }
}

/// Pointer intent is independent of SwiftUI layout changes during an animation.
struct HoverIntent {
    var entered: TimeInterval?
    var exited: TimeInterval?
    var suppressUntilExit = false

    mutating func action(inside: Bool, expanded: Bool, held: Bool, hoverEnabled: Bool,
                         now: TimeInterval, openDelay: TimeInterval, closeDelay: TimeInterval) -> Bool? {
        if inside {
            exited = nil
            guard !expanded, !held, hoverEnabled, !suppressUntilExit else { entered = nil; return nil }
            if entered == nil { entered = now }
            return now - entered! >= openDelay ? true : nil
        }
        entered = nil
        suppressUntilExit = false
        guard expanded, !held else { exited = nil; return nil }
        if exited == nil { exited = now }
        return now - exited! >= closeDelay ? false : nil
    }
}

struct FocusSession: Codable {
    var duration: Int = 25 * 60
    var remaining: Int = 25 * 60
    var deadline: Date?
    var running: Bool { deadline != nil }
    var hasActivity: Bool { running || (remaining > 0 && remaining < duration) }
    var progress: Double { min(1, max(0, Double(remaining) / Double(max(1, duration)))) }

    mutating func reset(minutes: Int) {
        duration = max(1, minutes) * 60
        remaining = duration
        deadline = nil
    }
    mutating func toggle(now: Date) {
        if deadline != nil { _ = tick(now: now); deadline = nil }
        else { if remaining <= 0 { remaining = duration }; deadline = now.addingTimeInterval(Double(remaining)) }
    }
    @discardableResult mutating func tick(now: Date) -> Bool {
        guard let end = deadline else { return false }
        remaining = max(0, Int(ceil(end.timeIntervalSince(now))))
        if remaining == 0 { deadline = nil; return true }
        return false
    }
}

struct MediaSnapshot {
    static let separator = "\u{1F}"
    let title: String
    let artist: String
    let album: String
    let playing: Bool
    let id: String
    let favorite: Bool?
    let playback: PlaybackTiming
    var key: String { [id, title, artist, album].joined(separator: Self.separator) }
    init?(_ text: String) {
        let fields = text.components(separatedBy: Self.separator)
        guard [5, 9, 10].contains(fields.count), !fields[0].isEmpty else { return nil }
        title = fields[0]; artist = fields[1]; album = fields[2]
        playing = fields[3] == "playing"; id = fields[4]
        favorite = fields.count == 10 ? (fields[9] == "true" ? true : (fields[9] == "false" ? false : nil)) : nil
        playback = fields.count >= 9 ? PlaybackTiming(duration: fields[5], position: fields[6], shuffle: fields[7], repeatMode: fields[8]) : PlaybackTiming()
    }
}

/// One axis per gesture; momentum cannot skip extra tracks or keep raising volume.
struct MusicGesture {
    enum Action: Equatable { case volume(Double), next, previous }
    enum Axis { case horizontal, vertical }
    var axis: Axis?
    var x = 0.0
    var y = 0.0
    var fired = false
    var lastTime = -Double.infinity
    mutating func reset() { axis = nil; x = 0; y = 0; fired = false }
    mutating func consume(dx: Double, dy: Double, began: Bool, ended: Bool, momentum: Bool,
                          now: Double, sensitivity: Double, volumeEnabled: Bool,
                          tracksEnabled: Bool, reverseVolume: Bool, reverseTracks: Bool) -> Action? {
        guard !momentum else { return nil }
        if began || now - lastTime > 0.22 { reset() }
        lastTime = now
        defer { if ended { reset() } }
        let dx = reverseTracks ? -dx : dx
        let dy = reverseVolume ? -dy : dy
        x += dx; y += dy
        if axis == nil {
            if abs(x) >= 7 && abs(x) > abs(y) * 1.35 { axis = .horizontal }
            else if abs(y) >= 7 && abs(y) > abs(x) * 1.35 { axis = .vertical }
        }
        switch axis {
        case .horizontal:
            guard tracksEnabled, !fired, abs(x) >= 65 / max(0.4, sensitivity) else { return nil }
            fired = true
            return x > 0 ? .next : .previous
        case .vertical:
            guard volumeEnabled else { return nil }
            let delta = y * 0.18 * sensitivity
            y = 0
            return delta == 0 ? nil : .volume(delta)
        case nil: return nil
        }
    }
}


struct PlaybackTiming {
    var duration = 0.0
    var basePosition = 0.0
    var sampledAt = Date()
    var hasPosition = false
    var shuffle: Bool?
    var repeatMode: String?
    init() {}
    init(duration: String, position: String, shuffle: String, repeatMode: String) {
        func number(_ value: String) -> Double? {
            guard let result = Double(value.replacingOccurrences(of: ",", with: ".")), result.isFinite, result >= 0 else { return nil }
            return result
        }
        self.duration = min(604800, number(duration) ?? 0)
        hasPosition = number(position) != nil
        basePosition = min(self.duration, number(position) ?? 0)
        self.shuffle = shuffle == "true" ? true : (shuffle == "false" ? false : nil)
        self.repeatMode = ["off", "one", "all"].contains(repeatMode) ? repeatMode : (repeatMode == "true" ? "all" : (repeatMode == "false" ? "off" : nil))
    }
    func position(at date: Date, playing: Bool) -> Double {
        min(duration, max(0, basePosition + (playing && hasPosition ? max(0, date.timeIntervalSince(sampledAt)) : 0)))
    }
    static func clock(_ seconds: Double) -> String {
        let value = seconds.isFinite ? Int(min(604800, max(0, seconds))) : 0
        return value >= 3600 ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) : String(format: "%d:%02d", value / 60, value % 60)
    }
}

struct PendingMediaCommand {
    let player: String
    let command: String
    let optional: Bool
    let identity: String?
}


enum ShelfSelection {
    static func select(_ url: URL, files: [URL], selected: Set<URL>, anchor: URL?, extend: Bool, toggle: Bool) -> Set<URL> {
        guard files.contains(url) else { return selected.intersection(files) }
        if extend, let anchor, let start = files.firstIndex(of: anchor), let end = files.firstIndex(of: url) {
            let range = Set(files[min(start, end)...max(start, end)])
            return toggle ? selected.union(range) : range
        }
        if toggle { var result = selected; if !result.insert(url).inserted { result.remove(url) }; return result }
        return [url]
    }
}

/// A login item described as data, so its shape can be asserted without touching the disk.
enum LoginItemSpec {
    static let label = "local.island.desktop.login"
    static let fileName = "local.island.desktop.login.plist"

    static func plist(executable: String) -> [String: Any] {
        ["Label": label,
         "ProgramArguments": [executable],
         "RunAtLoad": true,
         "KeepAlive": false,
         "ProcessType": "Interactive"]
    }

    /// A stored agent stays valid only while it points at this copy of the app.
    static func matches(_ stored: [String: Any], executable: String) -> Bool {
        guard stored["Label"] as? String == label,
              let arguments = stored["ProgramArguments"] as? [String], arguments == [executable] else { return false }
        return stored["RunAtLoad"] as? Bool == true
    }
}

/// Accessibility trust is keyed to the binary hash, so an approved app stops matching after a
/// rebuild while System Settings still lists it with the switch on.
enum HUDGrantHint: Equatable {
    case granted
    case neverGranted
    case lostAfterRebuild

    static func state(trusted: Bool, grantedBefore: Bool) -> HUDGrantHint {
        if trusted { return .granted }
        return grantedBefore ? .lostAfterRebuild : .neverGranted
    }
}

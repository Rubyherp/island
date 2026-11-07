import Foundation

/// The levels the user chose, kept away from Core Audio so the rules can be
/// asserted without touching an audio device.
///
/// Full is the *absence* of an entry. That is what makes "untouched" a state of
/// its own: an app with no entry is never tapped, so what you hear is exactly
/// what macOS would play, and there is no stored 100 to drift out of date.
struct MixerLevels: Equatable {
    private(set) var values: [String: Double] = [:]
    private(set) var preMuteValues: [String: Double] = [:]

    init() {}

    /// Reads the stored blob. Anything unreadable means "no levels", not a
    /// failed launch — a corrupt preference must not cost the whole panel.
    init(data: Data?) {
        guard let data,
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data) else { return }
        values = decoded.filter { $0.value.isFinite }
    }

    var isEmpty: Bool { values.isEmpty }

    /// A known app starts at full, which is also what an unknown one reads.
    func level(for bundleID: String) -> Double {
        values[bundleID] ?? 100
    }

    func isMuted(_ bundleID: String) -> Bool {
        level(for: bundleID) < 0.5
    }

    /// Stores a level and reports whether anything actually changed. At or above
    /// 99.5 the entry is dropped instead — the same threshold `wantsTap` uses,
    /// so storage and engine can never disagree about what "full" means. Loops
    /// within a hundredth of the current value are ignored, so a slider that
    /// redraws cannot rewrite the preference.
    @discardableResult
    mutating func set(_ percent: Double, for bundleID: String) -> Bool {
        let finite = percent.isFinite ? percent : 100
        let clamped = min(100, max(0, finite))
        if clamped >= 0.5 {
            preMuteValues.removeValue(forKey: bundleID)
        }
        if clamped >= 99.5 {
            return values.removeValue(forKey: bundleID) != nil
        }
        guard abs(level(for: bundleID) - clamped) > 0.01 else { return false }
        values[bundleID] = clamped
        return true
    }

    /// Mutes an audible channel (saving its previous level) or restores the level it had before mute.
    @discardableResult
    mutating func toggleMute(for bundleID: String) -> Double {
        let current = level(for: bundleID)
        if current < 0.5 {
            let restored = max(10, min(100, preMuteValues.removeValue(forKey: bundleID) ?? 100))
            _ = set(restored, for: bundleID)
            return restored
        } else {
            preMuteValues[bundleID] = current
            _ = set(0, for: bundleID)
            return 0
        }
    }

    func encode() -> Data? {
        try? JSONEncoder().encode(values)
    }

    /// Which of the apps that are making sound need a tap right now, in the
    /// order they were given. Apps at full are left alone.
    func tappedIDs(among producing: [String]) -> [String] {
        producing.filter { MixerVolume.wantsTap(percent: level(for: $0)) }
    }
}

/// When the engine has to be torn down and rebuilt.
enum MixerPlan {
    /// A rebuilt engine is needed when the set of taps changed, or when an
    /// engine is running and nothing needs one any more — the case that used to
    /// leave other apps muted for good.
    static func shouldRebuild(wanted: [String], tapped: [String], aggregatePresent: Bool) -> Bool {
        Set(wanted) != Set(tapped) || (wanted.isEmpty != !aggregatePresent)
    }
}

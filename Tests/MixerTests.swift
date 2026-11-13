import Foundation

/// The mixer's rules, asserted without an audio device: what a level means, when
/// it is remembered, and when the engine has to be rebuilt.
@main
struct MixerTests {
    static func main() {
        levels()
        storageAgreesWithTheEngine()
        taps()
        persistence()
        rebuilds()
        print("PASS: mixer levels, tap selection, persistence and rebuild decisions")
    }

    static func levels() {
        var levels = MixerLevels()
        assert(levels.isEmpty && levels.level(for: "com.example.app") == 100,
               "An app nobody has touched reads as full")

        assert(levels.set(45, for: "a"), "A new level is a change")
        assert(levels.level(for: "a") == 45 && !levels.isEmpty)
        assert(!levels.set(45, for: "a"), "Setting the same level again changes nothing")
        assert(!levels.set(45.004, for: "a"), "A redraw within a hundredth is ignored")
        assert(levels.set(45.5, for: "a") && levels.level(for: "a") == 45.5)

        assert(levels.set(100, for: "a"), "Returning to full is a change")
        assert(levels.level(for: "a") == 100 && levels.isEmpty,
               "Full is stored as no entry at all, so 'untouched' and 'set to 100' cannot diverge")
        assert(!levels.set(100, for: "a"), "Full on an untouched app changes nothing")

        assert(levels.set(45, for: "a") && levels.set(140, for: "a"),
               "Above full clamps down and counts as a change while a level exists")
        assert(levels.isEmpty, "Above full is clamped back to untouched")
        assert(!levels.set(140, for: "a"), "Above full on an untouched app changes nothing")

        assert(levels.set(-20, for: "a") && levels.level(for: "a") == 0,
               "Below zero clamps to silence and is remembered")
        assert(levels.set(Double.nan, for: "a") && levels.isEmpty,
               "A non-finite level cannot wedge the mixer; it reads as full")
        print("PASS: level rules — default full, duplicate ignored, full removes the entry, clamped at both ends")
    }

    /// The one invariant that keeps audio safe: whatever the store says, the
    /// engine agrees about whether that app should be tapped.
    static func storageAgreesWithTheEngine() {
        for step in stride(from: 0.0, through: 100.0, by: 0.5) {
            var levels = MixerLevels()
            levels.set(step, for: "a")
            let stored = levels.level(for: "a")
            assert(MixerVolume.wantsTap(percent: step) == !levels.isEmpty,
                   "At \(step)% the store and the engine disagree about tapping")
            assert(MixerVolume.wantsTap(percent: step) == MixerVolume.wantsTap(percent: stored),
                   "At \(step)% the stored level reads back as a different decision")
        }
        print("PASS: storage and engine agree on 'full' across the whole slider")
    }

    static func taps() {
        var levels = MixerLevels()
        levels.set(45, for: "quiet")
        levels.set(100, for: "full")
        levels.set(0, for: "muted")

        let wanted = levels.tappedIDs(among: ["quiet", "full", "muted", "unknown"])
        assert(wanted == ["quiet", "muted"], "Only apps below full are tapped, in the order given")
        assert(!wanted.contains("unknown"), "An app with no level is left alone")
        assert(levels.tappedIDs(among: []).isEmpty, "Nothing playing means nothing to tap")
        print("PASS: only apps below full are tapped, and a saved level does not tap an app that is not playing")
    }

    static func persistence() {
        var levels = MixerLevels()
        levels.set(29.910714285714285, for: "com.apple.Music")
        levels.set(0, for: "com.example.silent")
        guard let data = levels.encode() else { return assert(false, "Levels must encode") }

        let reloaded = MixerLevels(data: data)
        assert(reloaded == levels, "A round trip through the stored blob changes nothing")
        assert(reloaded.level(for: "com.apple.Music") == 29.910714285714285,
               "Fractional levels survive exactly — the reason they are stored as JSON, not a dictionary")
        assert(reloaded.level(for: "com.example.silent") == 0, "Silence is a value, not an absence")

        assert(MixerLevels(data: nil).isEmpty, "No stored blob means no levels")
        assert(MixerLevels(data: Data("{not: json}".utf8)).isEmpty, "Corrupt data is ignored, not fatal")
        assert(MixerLevels(data: Data("{}".utf8)).isEmpty, "An empty blob is empty levels")
        assert(MixerLevels(data: Data("{\"a\": 45}".utf8)).level(for: "a") == 45,
               "A hand-written blob still reads")
        assert(MixerLevels().encode().map { MixerLevels(data: $0).isEmpty } ?? false,
               "Nothing set encodes to a blob that decodes to nothing")
        var muteLevels = MixerLevels()
        _ = muteLevels.set(65, for: "com.spotify.client")
        assert(muteLevels.toggleMute(for: "com.spotify.client") == 0 && muteLevels.isMuted("com.spotify.client"))
        assert(abs(muteLevels.toggleMute(for: "com.spotify.client") - 65) < 0.01 && !muteLevels.isMuted("com.spotify.client"))
        _ = muteLevels.set(80, for: "com.apple.Safari")
        muteLevels.toggleSolo(for: "com.spotify.client", activeIDs: ["com.spotify.client", "com.apple.Safari"])
        assert(muteLevels.soloedID == "com.spotify.client")
        assert(muteLevels.isMuted("com.apple.Safari") && !muteLevels.isMuted("com.spotify.client"))
        muteLevels.toggleSolo(for: "com.spotify.client", activeIDs: ["com.spotify.client", "com.apple.Safari"])
        assert(muteLevels.soloedID == nil)
        assert(abs(muteLevels.level(for: "com.apple.Safari") - 80) < 0.01)
        muteLevels.resetAll()
        assert(muteLevels.isEmpty && muteLevels.level(for: "com.spotify.client") == 100 && muteLevels.level(for: "com.apple.Safari") == 100)
        print("PASS: levels persist through a JSON blob, fractional values included, and bad data is ignored")
    }

    static func rebuilds() {
        assert(!MixerPlan.shouldRebuild(wanted: ["a"], tapped: ["a"], aggregatePresent: true),
               "The same taps on a running engine need no rebuild")
        assert(MixerPlan.shouldRebuild(wanted: ["a", "b"], tapped: ["a"], aggregatePresent: true),
               "A new source needs a rebuild")
        assert(MixerPlan.shouldRebuild(wanted: ["b"], tapped: ["a"], aggregatePresent: true),
               "A different source needs a rebuild")
        assert(MixerPlan.shouldRebuild(wanted: [], tapped: ["a"], aggregatePresent: true),
               "Nothing left to tap tears the engine down — otherwise other apps stay muted")
        assert(MixerPlan.shouldRebuild(wanted: ["a"], tapped: [], aggregatePresent: false),
               "Something to tap with no engine starts one")
        assert(!MixerPlan.shouldRebuild(wanted: [], tapped: [], aggregatePresent: false),
               "Nothing wanted and nothing running is steady state")
        print("PASS: rebuild decisions — changed taps, teardown when empty, start when needed, steady when neither")
    }
}

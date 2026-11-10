import Foundation

/// The five system keys Island can act on, in the order macOS numbers them.
enum MediaKeyAction: Int, Hashable {
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
}

/// Reading a system-defined key event.
///
/// Volume, brightness and mute arrive as `NX_SYSDEFINED` with the key code in the
/// high half of `data1` and the press state in the low half. Nothing here touches
/// the event tap, so the decode can be asserted with a plain integer.
enum MediaKeyDecoder {
    static func press(data1: Int) -> (action: MediaKeyAction, down: Bool)? {
        let code = (data1 & 0xffff0000) >> 16
        let isDown = ((data1 & 0x0000ff00) >> 8) == 0xa
        guard let action = MediaKeyAction(rawValue: code) else { return nil }
        return (action, isDown)
    }
}

/// Which events the tap swallows.
///
/// A handled press is consumed so macOS does not draw its own bezel; the matching
/// **release is consumed too**, because macOS 26 can still draw the stock bezel
/// from the release after the press was already swallowed. Every other event is
/// passed through untouched.
struct MediaKeyTracker {
    private(set) var held: Set<MediaKeyAction> = []

    /// True when the event should be swallowed. `handle` is only consulted for a
    /// press; releases are decided by what the press did.
    mutating func press(_ action: MediaKeyAction, down: Bool, handle: (MediaKeyAction) -> Bool) -> Bool {
        if down {
            guard handle(action) else { return false }
            held.insert(action)
            return true
        }
        // A release is swallowed only for a press this tap handled, and the mark
        // is cleared either way so a stray second release passes through.
        return held.remove(action) != nil
    }

    mutating func reset() {
        held.removeAll()
    }
}

/// Whether the media-key tap still needs to be brought back.
///
/// The port surviving is not the same as the tap working: macOS disables a session
/// tap on a slow callback, on lock/unlock, and on user input, and a disabled tap
/// receives no further events — so "running" can be true while every volume and
/// brightness key goes straight past Island. The only trustworthy answer comes from
/// asking the tap itself, and a tap that cannot be re-enabled has to be rebuilt.
enum MediaKeyTapHealth {
    /// What the watchdog should do about the tap it just looked at.
    ///
    /// `start` and `revive` are separate on purpose: a tap that was never built is not an
    /// interruption, and counting the first build as a repair would make every launch report a
    /// fault that never happened.
    enum Action: Equatable {
        case leave
        case start
        case revive
    }

    static func action(configured: Bool, trusted: Bool, running: Bool, enabled: Bool) -> Action {
        guard configured, trusted else { return .leave }
        guard running else { return .start }
        return enabled ? .leave : .revive
    }
}

/// Which display the brightness keys address. External monitors keep their own
/// hardware controls, so the built-in panel wins even when an external display
/// is set as the primary display (`CGMainDisplayID()`).
enum BrightnessDisplay {
    static func target(online: [UInt32], main: UInt32, isBuiltin: (UInt32) -> Bool) -> UInt32 {
        online.first(where: isBuiltin) ?? main
    }
}


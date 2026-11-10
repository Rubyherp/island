import Foundation
import CoreGraphics

/// One display, described without AppKit so the placement rules can be asserted in a CLI test.
struct ScreenInfo: Equatable {
    var id: String
    var frame: CGRect
    var safeTop: CGFloat
    var name: String
    var builtIn: Bool

    var hasNotch: Bool { safeTop > 0 }
}

/// Where one display's island sits.
struct IslandPlacement: Equatable {
    var id: String
    var topInset: CGFloat
    var hasNotch: Bool
    var compactWidth: CGFloat
    /// The notch's own width, or 0 on a display without one. Mirrors centre their wings on it.
    var notchWidth: CGFloat
    var pill: CGRect
    var displayName: String
}

/// One island per display, and one overlay on the display you are actually looking at.
///
/// The rules live here rather than in `AppDelegate` because they are the part a second monitor
/// exercises and a single-monitor Mac cannot show: given the screens, the placements, the mirrors
/// and the HUD's target display all follow from arithmetic that can be asserted.
enum IslandSurfaces {
    /// A display without a notch still gets a pill; this is the width it rests at.
    static let pillWidth: CGFloat = 192
    /// macOS draws no safe area on an external display, but the island still needs height.
    static let pillInset: CGFloat = 30

    static func placement(_ screen: ScreenInfo, restingWidth: CGFloat) -> IslandPlacement {
        let inset = max(pillInset, screen.safeTop)
        let width = screen.hasNotch ? restingWidth : pillWidth
        return IslandPlacement(id: screen.id,
                               topInset: inset,
                               hasNotch: screen.hasNotch,
                               compactWidth: width,
                               notchWidth: screen.hasNotch ? restingWidth : 0,
                               pill: CGRect(x: screen.frame.midX - width / 2,
                                            y: screen.frame.maxY - inset,
                                            width: width, height: inset),
                               displayName: screen.name)
    }

    /// Every other display keeps a pill of its own. Ordered like `screens`, so a rebuild is stable.
    static func mirrors(active: String, screens: [ScreenInfo]) -> [String] {
        screens.map(\.id).filter { $0 != active }
    }

    /// Why a mirror exists: so the island is somewhere on every screen, not only the chosen one.
    static func isMirror(_ id: String, active: String) -> Bool { id != active }

    /// Which display the overlay belongs on.
    ///
    /// Brightness is a property of the built-in panel — external monitors keep their own hardware
    /// controls — so those keys always answer on that screen. Volume and mute follow the pointer,
    /// which is what "the display I am using" means without asking the user to declare one.
    static func hudScreen(point: CGPoint, screens: [ScreenInfo], builtIn: String?, brightness: Bool) -> String? {
        guard !screens.isEmpty else { return nil }
        if brightness {
            return screens.first(where: { $0.id == builtIn })?.id ?? screens.first?.id
        }
        if let under = screens.first(where: { $0.frame.contains(point) }) { return under.id }
        return screens.first(where: { $0.id == builtIn })?.id ?? screens.first?.id
    }

    /// The display a pointer sits on, used to decide which island should answer a gesture.
    static func screen(at point: CGPoint, screens: [ScreenInfo]) -> String? {
        screens.first(where: { $0.frame.contains(point) })?.id
    }
}

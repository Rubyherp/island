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

/// What hovering a compact island on another display should do. Keeping this decision beside the
/// display rules prevents the mirror from drifting away from the active island's hover settings.
enum MirrorHoverTarget: Equatable {
    case none
    case preview
    case full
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

    /// The compact activity layout always has a stable centre plus two wings. A real notch supplies
    /// that centre on the Mac; a display without one uses the fallback pill width as a virtual notch
    /// so moving the live panel between displays does not change its format.
    static func compactWidth(_ placement: IslandPlacement, showsActivity: Bool,
                             wingWidth: CGFloat) -> CGFloat {
        let centre = placement.hasNotch ? placement.notchWidth : placement.compactWidth
        return centre + (showsActivity ? wingWidth * 2 : 0)
    }

    static func compactPill(_ placement: IslandPlacement, showsActivity: Bool,
                            wingWidth: CGFloat) -> CGRect {
        let width = compactWidth(placement, showsActivity: showsActivity, wingWidth: wingWidth)
        return CGRect(x: placement.pill.midX - width / 2, y: placement.pill.minY,
                      width: width, height: placement.pill.height)
    }

    /// Mirrors obey the same hover mode as the active island: bounce mode waits for a click,
    /// regular hover opens, and Small Hover Preview decides which presentation opens.
    static func mirrorHoverTarget(hoverEnabled: Bool, hoverBounce: Bool,
                                  hoverPreview: Bool) -> MirrorHoverTarget {
        guard hoverEnabled, !hoverBounce else { return .none }
        return hoverPreview ? .preview : .full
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

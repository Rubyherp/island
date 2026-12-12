import Foundation
import CoreGraphics

/// One island per display: where each pill lands, which displays are mirrors, and which display an
/// overlay belongs on.
@main
struct SurfaceTests {
    static let builtIn = ScreenInfo(id: "1", frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                    safeTop: 32, name: "Built-in Retina Display", builtIn: true)
    static let external = ScreenInfo(id: "3", frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
                                     safeTop: 0, name: "Studio Display", builtIn: false)

    static func main() {
        // The built-in screen keeps the notch geometry it had, at the width the notch reports.
        let notch = IslandSurfaces.placement(builtIn, restingWidth: 190)
        assert(notch.topInset == 32, "The notch's inset is the safe area, not the 30pt floor")
        assert(notch.hasNotch && notch.compactWidth == 190, "A notched display rests at the notch's width")
        assert(notch.pill == CGRect(x: 1512 / 2 - 95, y: 982 - 32, width: 190, height: 32),
               "The pill hangs from the top edge, centred: \(notch.pill)")
        print("PASS: a notched display places its pill at the notch, at the width the notch reports")

        // A display without a notch gets the same shape at the fallback width and height, centred on
        // its own frame — not on the built-in screen's.
        let plain = IslandSurfaces.placement(external, restingWidth: 190)
        assert(plain.topInset == 30, "An external display still needs height: the 30pt floor applies")
        assert(!plain.hasNotch && plain.compactWidth == 192, "No notch means the 192pt pill")
        assert(plain.pill == CGRect(x: 1512 + 2560 / 2 - 96, y: 1440 - 30, width: 192, height: 30),
               "The pill is centred on the external frame: \(plain.pill)")
        assert(plain.pill.midX == external.frame.midX)
        print("PASS: a display without a notch gets a centred 192pt pill on its own frame")

        // Activity uses the same centre-plus-wings format on both kinds of display. The external
        // display's 192pt fallback acts as a virtual notch instead of squeezing both controls into it.
        assert(IslandSurfaces.compactWidth(notch, showsActivity: true, wingWidth: 36) == 262)
        assert(IslandSurfaces.compactWidth(plain, showsActivity: true, wingWidth: 36) == 264)
        assert(IslandSurfaces.compactPill(plain, showsActivity: true, wingWidth: 36)
            == CGRect(x: external.frame.midX - 132, y: 1410, width: 264, height: 30))
        assert(IslandSurfaces.compactWidth(plain, showsActivity: false, wingWidth: 36) == 192)
        print("PASS: notched and external displays use the same centre-plus-wings activity format")

        // Mirrors are every other display, in screen order, and never the active one twice.
        let screens = [builtIn, external]
        assert(IslandSurfaces.mirrors(active: "1", screens: screens) == ["3"])
        assert(IslandSurfaces.mirrors(active: "3", screens: screens) == ["1"])
        assert(IslandSurfaces.mirrors(active: "1", screens: [builtIn]).isEmpty,
               "One display means no mirrors, which is how the single-screen Mac stays unchanged")
        assert(IslandSurfaces.isMirror("3", active: "1") && !IslandSurfaces.isMirror("1", active: "1"))
        print("PASS: every display except the active one is a mirror, in screen order")

        // A mirror follows the same hover preferences as the active island instead of hard-coding
        // a preview. Bounce mode and disabled hover both wait for a click.
        assert(IslandSurfaces.mirrorHoverTarget(hoverEnabled: true, hoverBounce: false,
                                                hoverPreview: true) == .preview)
        assert(IslandSurfaces.mirrorHoverTarget(hoverEnabled: true, hoverBounce: false,
                                                hoverPreview: false) == .full)
        assert(IslandSurfaces.mirrorHoverTarget(hoverEnabled: true, hoverBounce: true,
                                                hoverPreview: true) == .none)
        assert(IslandSurfaces.mirrorHoverTarget(hoverEnabled: false, hoverBounce: false,
                                                hoverPreview: true) == .none)
        print("PASS: every display uses the same hover opening mode")

        // Volume and mute follow the pointer; brightness answers on the built-in panel, because an
        // external display keeps its own hardware brightness.
        assert(IslandSurfaces.hudScreen(point: CGPoint(x: 400, y: 500), screens: screens, builtIn: "1", brightness: false) == "1")
        assert(IslandSurfaces.hudScreen(point: CGPoint(x: 2500, y: 500), screens: screens, builtIn: "1", brightness: false) == "3",
               "A volume key pressed while working on the external display overlays there")
        assert(IslandSurfaces.hudScreen(point: CGPoint(x: 2500, y: 500), screens: screens, builtIn: "1", brightness: true) == "1",
               "Brightness still belongs to the built-in panel")
        assert(IslandSurfaces.hudScreen(point: CGPoint(x: 5000, y: 5000), screens: screens, builtIn: "1", brightness: false) == "1",
               "A pointer outside every display falls back to the built-in screen, never to no screen")
        assert(IslandSurfaces.hudScreen(point: .zero, screens: [], builtIn: nil, brightness: false) == nil,
               "No displays means no target, not a crash")
        print("PASS: the overlay follows the pointer for volume and the built-in panel for brightness")

        // The display under a point decides which island answers a gesture.
        assert(IslandSurfaces.screen(at: CGPoint(x: 10, y: 10), screens: screens) == "1")
        assert(IslandSurfaces.screen(at: CGPoint(x: 2000, y: 10), screens: screens) == "3")
        assert(IslandSurfaces.screen(at: CGPoint(x: -50, y: 10), screens: screens) == nil)
        print("PASS: a point maps to the display that contains it, and to nothing when it contains none")
    }
}

import AppKit
import SwiftUI
import CoreGraphics
import QuartzCore

/// NX_SYSDEFINED: the CGEventType carrying media, volume, and brightness keys.
private let systemDefinedType: UInt32 = 14

/// What the overlay is currently showing. Kept value-typed so the view can animate on change
/// and so tests never need a window.
enum HUDKind: Equatable {
    case volume(Double, muted: Bool)
    case brightness(Double)
    case battery(Int, charging: Bool)
    case batteryLow(Int)
    case message(title: String, detail: String, symbol: String)

    /// 0...100 for the bar. Muting empties the bar rather than freezing the last level.
    var level: Double {
        switch self {
        case .volume(let value, let muted): return muted ? 0 : min(100, max(0, value))
        case .brightness(let value): return min(100, max(0, value))
        case .battery(let value, _), .batteryLow(let value): return min(100, max(0, Double(value)))
        case .message: return 0
        }
    }

    var showsBar: Bool {
        if case .message = self { return false }
        return true
    }

    var symbol: String {
        switch self {
        case .volume(let value, let muted):
            if muted || value <= 0.5 { return "speaker.slash.fill" }
            return value < 34 ? "speaker.wave.1.fill" : (value < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
        case .brightness(let value):
            return value < 50 ? "sun.min.fill" : "sun.max.fill"
        case .battery(let value, let charging):
            if charging { return "battery.100percent.bolt" }
            if value <= 10 { return "battery.0percent" }
            if value <= 25 { return "battery.25percent" }
            if value <= 50 { return "battery.50percent" }
            if value <= 75 { return "battery.75percent" }
            return "battery.100percent"
        case .batteryLow(let value):
            return value <= 10 ? "battery.0percent" : "battery.25percent"
        case .message(_, _, let symbol):
            return symbol
        }
    }

    /// Mute and zero volume read as muted so the overlay never claims sound is audible.
    var valueLabel: String {
        switch self {
        case .volume(_, let muted): return muted ? "Muted" : "\(Int(level.rounded()))%"
        case .brightness: return "\(Int(level.rounded()))%"
        case .battery(let value, _), .batteryLow(let value): return "\(value)%"
        case .message: return ""
        }
    }

    var title: String {
        switch self {
        case .battery(_, let charging): return charging ? "Charging" : "On battery"
        case .batteryLow: return "Battery low"
        case .message(let title, _, _): return title
        default: return ""
        }
    }

    var detail: String {
        switch self {
        case .battery(let value, _), .batteryLow(let value): return "\(value)%"
        case .message(_, let detail, _): return detail
        default: return ""
        }
    }

    var warningColor: Color? {
        switch self {
        case .battery(let value, let charging) where !charging && value <= 10:
            return .red
        case .battery(let value, let charging) where !charging && value <= 20:
            return .orange
        case .batteryLow(let value):
            return value <= 10 ? .red : .orange
        default:
            return nil
        }
    }

    var displayDuration: TimeInterval {
        switch self {
        case .battery: return 2.4
        case .batteryLow: return 2.8
        case .message: return 2.2
        case .volume, .brightness: return 1.15
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .volume: return "Volume \(valueLabel)"
        case .brightness: return "Brightness \(valueLabel)"
        case .battery(_, let charging): return "Battery \(level.rounded() == 100 ? "full" : valueLabel), \(charging ? "charging" : "on battery")"
        case .batteryLow: return "Battery low, \(valueLabel)"
        case .message(let title, let detail, _): return detail.isEmpty ? title : "\(title), \(detail)"
        }
    }
}

/// Private DisplayServices symbols: macOS has no public brightness setter, and the framework's
/// binary lives in the dyld shared cache, so symbols are resolved by name at first use.
/// Everything degrades to "unavailable" instead of crashing if Apple moves them.
enum SystemBrightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool

    private static let image = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getter = resolve("DisplayServicesGetBrightness", GetFn.self)
    private static let setter = resolve("DisplayServicesSetBrightness", SetFn.self)
    private static let canChange = resolve("DisplayServicesCanChangeBrightness", CanChangeFn.self)

    private static func resolve<T>(_ name: String, _ type: T.Type) -> T? {
        guard let image, let symbol = dlsym(image, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    /// Only the built-in display is addressed: external monitors keep their own hardware controls.
    /// Looks up the online built-in panel first so making an external monitor the primary display
    /// (`CGMainDisplayID()`) does not disable brightness keys on the MacBook's own screen.
    private static func displayID() -> CGDirectDisplayID {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return CGMainDisplayID()
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else {
            return CGMainDisplayID()
        }
        return BrightnessDisplay.target(online: Array(displays.prefix(Int(count))),
                                        main: CGMainDisplayID()) { CGDisplayIsBuiltin($0) != 0 }
    }

    static var supported: Bool {
        guard getter != nil, setter != nil, let canChange else { return false }
        return canChange(displayID())
    }

    static func value() -> Double? {
        guard let getter else { return nil }
        var result: Float = 0
        guard getter(displayID(), &result) == 0, result.isFinite else { return nil }
        return Double(min(1, max(0, result))) * 100
    }

    @discardableResult
    static func set(_ percent: Double) -> Bool {
        guard let setter else { return false }
        return setter(displayID(), Float(min(1, max(0, percent / 100)))) == 0
    }
}

/// Volume and brightness keys arrive as system-defined events. Consuming one is what suppresses
/// the stock bezel, and consuming requires Accessibility trust, so the tap is only started when
/// the user opts in. Anything Island cannot act on is passed straight through to macOS.
final class MediaKeyTap {
    typealias Action = MediaKeyAction

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    /// Keys whose key-down Island handled. Their key-up is swallowed too: macOS 26 can draw the
    /// stock bezel from the release event even after the press was consumed.
    private var tracker = MediaKeyTracker()
    /// Return true to consume the key, false to let macOS handle it.
    var handle: ((Action) -> Bool)?
    var running: Bool { port != nil }

    /// Asks the tap itself. A disabled tap receives no events, so `running` alone says nothing.
    var isEnabled: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Re-enables a tap the system switched off, and rebuilds it when the port itself has gone
    /// stale — the state left behind by a fast user switch or a session change.
    @discardableResult
    func revive() -> Bool {
        guard let port else { return start() }
        if CGEvent.tapIsEnabled(tap: port) { return true }
        CGEvent.tapEnable(tap: port, enable: true)
        if CGEvent.tapIsEnabled(tap: port) { return true }
        stop()
        return start()
    }

    @discardableResult
    func start() -> Bool {
        stop()
        guard AXIsProcessTrusted() else { return false }
        // NX_SYSDEFINED (14) has no Swift case name on CGEventType, so the raw value is used.
        let mask = CGEventMask(1) << systemDefinedType
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: mask,
                                           callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
            // A slow callback or a user change disables the tap; re-arm so keys never go dead.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard type.rawValue == systemDefinedType, let press = MediaKeyTap.press(for: event) else {
                return Unmanaged.passUnretained(event)
            }
            let swallow = tap.tracker.press(press.action, down: press.down) { action in
                tap.handle?(action) ?? false
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else { return false }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        source = nil
        port = nil
        tracker.reset()
    }

    deinit { stop() }

    /// Key code and press state live in the low-level data1 field of the NX_SYSDEFINED event.
    static func press(for event: CGEvent) -> (action: Action, down: Bool)? {
        guard let nsEvent = NSEvent(cgEvent: event), nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8 else { return nil }
        return MediaKeyDecoder.press(data1: nsEvent.data1)
    }
}

final class HudState: ObservableObject {
    @Published var kind: HUDKind = .volume(50, muted: false)
    @Published var accent = Color.white
    /// Reduce Motion turns the bar's own tween off; the value still updates instantly.
    @Published var animate = true
    @Published var presented = false
}

/// A single reusable overlay, positioned under the notch. It ignores the pointer entirely so it
/// can never block the Island panel, the shelf, or a drag in progress.
final class HudPresenter {
    private let state = HudState()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?
    private var generation = 0

    var isVisible: Bool { panel.map { $0.isVisible && $0.alphaValue > 0 } ?? false }

    func show(_ kind: HUDKind, below frame: NSRect, color: Color, motion: Double = 0.18) {
        let window = panel ?? makePanel()
        panel = window
        let wasVisible = window.isVisible && window.alphaValue > 0
        state.animate = motion > 0
        state.accent = color
        state.kind = kind
        position(below: frame)
        window.alphaValue = 1
        window.orderFrontRegardless()
        if !wasVisible {
            state.presented = !state.animate
            if state.animate {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    state.presented = true
                }
            }
        } else {
            state.presented = true
        }
        generation += 1
        let revision = generation
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == revision else { return }
            self.fade()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + kind.displayDuration, execute: work)
    }

    /// Re-positioned whenever Island resizes or moves to another display.
    func position(below frame: NSRect, animated: Bool = false) {
        guard let panel else { return }
        let size = panel.frame.size
        let target = NSRect(x: frame.midX - size.width / 2, y: frame.minY - size.height - 10,
                            width: size.width, height: size.height)
        if animated && panel.isVisible && state.animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.25, 1)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: false)
        }
    }

    /// Another app can own the screen for a moment — a display wake, a space change, a
    /// full-screen transition — and the overlay is ordered behind it. Re-assert the level.
    func reassert() {
        guard let panel, panel.isVisible, panel.alphaValue > 0 else { return }
        panel.level = .statusBar
        panel.orderFrontRegardless()
    }

    func dismiss() {
        generation += 1
        hideWork?.cancel(); hideWork = nil
        state.presented = false
        panel?.orderOut(nil)
        panel = nil
    }

    private func fade() {
        guard let panel else { return }
        if state.animate {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                state.presented = false
            }
        } else {
            state.presented = false
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = state.animate ? 0.2 : 0
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            // A newer key press during the fade keeps the overlay on screen.
            guard let self, let panel = self.panel, panel.alphaValue == 0 else { return }
            panel.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 190, height: 44),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.alphaValue = 0
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: HudView(state: state))
        host.sizingOptions = []
        window.contentView = host
        return window
    }
}

struct HudView: View {
    @ObservedObject var state: HudState
    var accent: Color { state.kind.warningColor ?? state.accent }
    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: state.kind.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 21)
            if state.kind.showsBar {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(accent)
                            .frame(width: max(state.kind.level == 0 ? 0 : 4, geo.size.width * state.kind.level / 100))
                    }
                }.frame(height: 6)
                Text(state.kind.valueLabel)
                    .font(.system(size: 10, weight: .medium)).monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.gray).frame(width: 38, alignment: .trailing)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.kind.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    Text(state.kind.detail).font(.system(size: 9)).foregroundStyle(.gray).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 190, height: 44)
        .background(.black, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.12)))
        .scaleEffect(state.presented ? 1 : 0.9, anchor: .top)
        .offset(y: state.presented ? 0 : -6)
        .opacity(state.presented ? 1 : 0)
        .environment(\.colorScheme, .dark)
        .animation(state.animate ? .spring(response: 0.24, dampingFraction: 0.82) : nil, value: state.kind)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.kind.accessibilityLabel)
    }
}

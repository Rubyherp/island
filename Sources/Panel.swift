import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    var onPointerEvent: (() -> Void)?
    /// Screen-coordinate hit rect so the transparent stage around the compact/preview
    /// island passes clicks and scrolls straight through to apps below.
    var hitTestScreenRect: (() -> NSRect)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func mouseEntered(with event: NSEvent) { onPointerEvent?() }
    override func mouseExited(with event: NSEvent) { onPointerEvent?() }
    override func mouseMoved(with event: NSEvent) { onPointerEvent?() }
}

final class IslandHostingView: NSHostingView<IslandView> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let panel = window as? IslandPanel, let screenRect = panel.hitTestScreenRect?() {
            if !screenRect.contains(NSEvent.mouseLocation) { return nil }
        }
        return super.hitTest(point)
    }
}

func makeIslandPanel(model: IslandState, prefs: Preferences) -> IslandPanel {
    let panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.acceptsMouseMovedEvents = true

    let host = IslandHostingView(rootView: IslandView(model: model, prefs: prefs))
    // Hidden expanded content still has an intrinsic size. Do not let that size
    // become the panel's minimum size and prevent collapse after the first open.
    host.sizingOptions = []
    host.wantsLayer = true
    host.layerContentsPlacement = .top
    host.layer?.masksToBounds = true
    host.addTrackingArea(NSTrackingArea(rect: .zero,
                                        options: [.mouseEnteredAndExited, .mouseMoved,
                                                  .activeAlways, .inVisibleRect],
                                        owner: panel, userInfo: nil))
    panel.contentView = host
    panel.contentMinSize = .zero
    panel.minSize = .zero
    return panel
}

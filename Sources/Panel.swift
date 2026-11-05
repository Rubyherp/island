import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    var onPointerEvent: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func mouseEntered(with event: NSEvent) { onPointerEvent?() }
    override func mouseExited(with event: NSEvent) { onPointerEvent?() }
    override func mouseMoved(with event: NSEvent) { onPointerEvent?() }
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

    let host = NSHostingView(rootView: IslandView(model: model, prefs: prefs))
    // Hidden expanded content still has an intrinsic size. Do not let that size
    // become the panel's minimum size and prevent collapse after the first open.
    host.sizingOptions = []
    host.wantsLayer = true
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

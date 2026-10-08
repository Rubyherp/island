import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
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

    let host = NSHostingView(rootView: IslandView(model: model, prefs: prefs))
    // Hidden expanded content still has an intrinsic size. Do not let that size
    // become the panel's minimum size and prevent collapse after the first open.
    host.sizingOptions = []
    host.wantsLayer = true
    host.layer?.masksToBounds = true
    panel.contentView = host
    panel.contentMinSize = .zero
    panel.minSize = .zero
    return panel
}

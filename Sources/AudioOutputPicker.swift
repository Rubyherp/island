import AppKit
import SwiftUI

/// Native menu tracking keeps the island open until selection or dismissal.
struct AudioOutputPicker: NSViewRepresentable {
    @ObservedObject var outputs: AudioOutputs
    let model: IslandState
    var iconOnly = false
    func makeCoordinator() -> Coordinator { Coordinator(outputs: outputs, model: model) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "Output", target: context.coordinator, action: #selector(Coordinator.open(_:)))
        button.isBordered = false
        button.font = .systemFont(ofSize: 10, weight: .medium)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.lineBreakMode = .byTruncatingTail
        button.contentTintColor = .secondaryLabelColor
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        let current = outputs.selected
        button.title = iconOnly ? "" : (current?.name ?? "Output")
        button.imagePosition = iconOnly ? .imageOnly : .imageLeading
        button.image = NSImage(systemSymbolName: iconOnly ? "airplay.audio" : (current?.symbol ?? "airplay.audio"), accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        button.toolTip = "Sound output: \(current?.name ?? "Choose a device")"
        button.setAccessibilityLabel("Sound output: \(current?.name ?? "Choose a device")")
    }
    final class Coordinator: NSObject {
        let outputs: AudioOutputs
        let model: IslandState
        init(outputs: AudioOutputs, model: IslandState) { self.outputs = outputs; self.model = model }
        @objc func open(_ sender: NSButton) {
            model.interacting = true
            defer { model.interacting = false }
            outputs.refresh()
            let menu = NSMenu(title: "Sound output")
            menu.autoenablesItems = false
            let heading = menu.addItem(withTitle: "Sound output", action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(.separator())
            for output in outputs.devices {
                let item = menu.addItem(withTitle: output.name, action: #selector(select(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = output
                item.state = output.id == outputs.selectedID ? .on : .off
                item.image = NSImage(systemSymbolName: output.symbol, accessibilityDescription: nil)
            }
            if outputs.devices.isEmpty {
                let item = menu.addItem(withTitle: "No connected audio outputs", action: nil, keyEquivalent: "")
                item.isEnabled = false
            }
            if !outputs.error.isEmpty {
                menu.addItem(.separator())
                let item = menu.addItem(withTitle: outputs.error, action: nil, keyEquivalent: "")
                item.isEnabled = false
            }
            menu.addItem(.separator())
            let settings = menu.addItem(withTitle: "Sound Settings…", action: #selector(soundSettings), keyEquivalent: "")
            settings.target = self
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
        }
        @objc func select(_ sender: NSMenuItem) {
            guard let output = sender.representedObject as? AudioOutput else { return }
            if outputs.select(output) { model.feedback(.control); model.showGestureHint(output.name) }
            else { model.showGestureHint(outputs.error) }
        }
        @objc func soundSettings() {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/PreferencePanes/Sound.prefPane"))
        }
    }
}

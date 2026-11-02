import SwiftUI

extension SettingsView {
    var layoutSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            card("QUICK CONTROLS") {
                Text("Use the arrows to reorder controls. Switch off anything you don’t need.").font(.system(size: 10)).foregroundStyle(.secondary)
                ForEach(prefs.controlOrder, id: \.self) { id in
                    if let control = QuickControl(rawValue: id), let index = prefs.controlOrder.firstIndex(of: id) {
                        HStack(spacing: 10) {
                            Toggle(control.title, isOn: Binding(get: { !prefs.hiddenControls.contains(id) }, set: { enabled in
                                prefs.hiddenControls = enabled ? prefs.hiddenControls.filter { $0 != id } : Array(Set(prefs.hiddenControls + [id]))
                            })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                            Spacer()
                            Button { moveControl(index, by: -1) } label: { Image(systemName: "chevron.up").frame(width: 24, height: 24) }
                                .disabled(index == 0).accessibilityLabel("Move \(control.title) left")
                            Button { moveControl(index, by: 1) } label: { Image(systemName: "chevron.down").frame(width: 24, height: 24) }
                                .disabled(index == prefs.controlOrder.count - 1).accessibilityLabel("Move \(control.title) right")
                        }.buttonStyle(.plain)
                    }
                }
                if !prefs.hiddenControls.contains("shortcuts") {
                    TextField("Exact name from the Shortcuts app", text: $prefs.shortcutName).textFieldStyle(.roundedBorder).font(.system(size: 11)).accessibilityLabel("Apple Shortcut name")
                    Text("Runs only when you click its button. Shortcuts handles any permissions or confirmation.").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            card("VISIBLE TABS") {
                ForEach(prefs.tabOrder, id: \.self) { index in
                    let title = IslandTab(rawValue: index)?.title ?? "Tab \(index)"
                    HStack(spacing: 10) {
                        Toggle(title, isOn: Binding(get: { prefs.visibleTabs.contains(index) }, set: { enabled in
                            let tabs = enabled ? Array(Set(prefs.visibleTabs + [index])).sorted() : prefs.visibleTabs.filter { $0 != index }
                            if !tabs.isEmpty { prefs.visibleTabs = tabs }
                        })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                            .disabled(prefs.visibleTabs.count == 1 && prefs.visibleTabs.contains(index))
                        Spacer()
                        Button { moveTab(index, by: -1) } label: { Image(systemName: "chevron.up").frame(width: 24, height: 24) }
                            .disabled(prefs.tabOrder.first == index).accessibilityLabel("Move \(title) left")
                        Button { moveTab(index, by: 1) } label: { Image(systemName: "chevron.down").frame(width: 24, height: 24) }
                            .disabled(prefs.tabOrder.last == index).accessibilityLabel("Move \(title) right")
                    }.buttonStyle(.plain)
                }
                Text("Use the arrows to reorder tabs. Keep at least one tab. Opening an activity or quick control can temporarily reveal its hidden tab.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            card("DISPLAY SIZES") {
                row("Preview width", detail: "The small view shown on hover.") {
                    Slider(value: $prefs.previewWidth, in: 320...440, step: 10).frame(width: 115)
                    Text("\(Int(prefs.previewWidth)) pt").font(.system(size: 10)).monospacedDigit().frame(width: 42)
                }
                row("Full panel width", detail: "Open an activity, or hover over the expand button.") {
                    Slider(value: $prefs.fullWidth, in: 480...600, step: 10).frame(width: 115)
                    Text("\(Int(prefs.fullWidth)) pt").font(.system(size: 10)).monospacedDigit().frame(width: 42)
                }
                Text("Compact width follows your notch. When both music and a timer are active, each gets its own clickable side.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
    func moveTab(_ index: Int, by offset: Int) {
        guard let position = prefs.tabOrder.firstIndex(of: index) else { return }
        let destination = position + offset
        guard prefs.tabOrder.indices.contains(destination) else { return }
        var updated = prefs.tabOrder
        updated.swapAt(position, destination)
        prefs.tabOrder = updated
    }
    func moveControl(_ index: Int, by offset: Int) {
        let destination = index + offset
        guard prefs.controlOrder.indices.contains(destination) else { return }
        var updated = prefs.controlOrder
        updated.swapAt(index, destination)
        prefs.controlOrder = updated
    }
}

import SwiftUI

extension SettingsView {
    var layoutSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            card("QUICK CONTROLS") {
                Text("Drag a row by its handle to move it. Switch off anything you don’t need.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                ControlOrderList(prefs: prefs)
                if !prefs.hiddenControls.contains("shortcuts") {
                    TextField("Exact name from the Shortcuts app", text: $prefs.shortcutName).textFieldStyle(.roundedBorder).font(.system(size: 11)).accessibilityLabel("Apple Shortcut name")
                    Text("Runs only when you click its button. Shortcuts handles any permissions or confirmation.").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            card("VISIBLE TABS") {
                TabOrderList(prefs: prefs)
                Text("Drag a row by its handle to reorder tabs. Keep at least one tab. Opening an activity or quick control can temporarily reveal its hidden tab.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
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
}

/// The tab list and the control list both reorder the same way: pick a row up by
/// its handle, and every half-row the pointer crosses swaps it with its
/// neighbour. The list measures itself instead of assuming a row height, which
/// is what makes the arithmetic survive a font or padding change.
private struct ControlOrderList: View {
    @ObservedObject var prefs: Preferences
    @State private var dragging: String?
    @State private var translation: CGFloat = 0
    @State private var applied = 0
    @State private var listHeight: CGFloat = 0
    private let space = "island-control-order"
    private let spacing: CGFloat = 4

    private var pitch: CGFloat {
        let count = CGFloat(max(1, prefs.controlOrder.count))
        return max(20, (listHeight + spacing) / count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(prefs.controlOrder, id: \.self) { id in
                if let control = QuickControl(rawValue: id) {
                    row(id: id, control: control)
                }
            }
        }
        .coordinateSpace(name: space)
        .background(GeometryReader { proxy in
            Color.clear.onAppear { listHeight = proxy.size.height }
                .onChange(of: prefs.controlOrder.count) { _, _ in listHeight = proxy.size.height }
        })
    }

    private func row(id: String, control: QuickControl) -> some View {
        let lifted = dragging == id
        return HStack(spacing: 10) {
            dragHandle(help: "Drag \(control.title) to reorder")
                .gesture(drag(id: id))
            Toggle(control.title, isOn: Binding(get: { !prefs.hiddenControls.contains(id) }, set: { enabled in
                prefs.hiddenControls = enabled ? prefs.hiddenControls.filter { $0 != id } : Array(Set(prefs.hiddenControls + [id]))
            })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 6)
        .background(prefs.color.opacity(lifted ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 7))
        .offset(y: lifted ? translation - CGFloat(applied) * pitch : 0)
        .zIndex(lifted ? 1 : 0)
        .shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: lifted ? 6 : 0, y: 2)
        .accessibilityActions {
            Button("Move up") { move(id, by: -1) }
            Button("Move down") { move(id, by: 1) }
        }
    }

    private func drag(id: String) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(space))
            .onChanged { value in
                dragging = id
                translation = value.translation.height
                let shift = Int((translation / pitch).rounded())
                if shift != applied {
                    move(id, by: shift - applied)
                    applied = shift
                }
            }
            .onEnded { _ in
                dragging = nil
                translation = 0
                applied = 0
            }
    }

    private func move(_ id: String, by offset: Int) {
        guard offset != 0, let from = prefs.controlOrder.firstIndex(of: id) else { return }
        let to = min(prefs.controlOrder.count - 1, max(0, from + offset))
        prefs.controlOrder = LayoutOrder.move(prefs.controlOrder, from: from, to: to)
    }
}

private struct TabOrderList: View {
    @ObservedObject var prefs: Preferences
    @State private var dragging: Int?
    @State private var translation: CGFloat = 0
    @State private var applied = 0
    @State private var listHeight: CGFloat = 0
    private let space = "island-tab-order"
    private let spacing: CGFloat = 4

    private var pitch: CGFloat {
        let count = CGFloat(max(1, prefs.tabOrder.count))
        return max(20, (listHeight + spacing) / count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(prefs.tabOrder, id: \.self) { raw in
                row(raw)
            }
        }
        .coordinateSpace(name: space)
        .background(GeometryReader { proxy in
            Color.clear.onAppear { listHeight = proxy.size.height }
                .onChange(of: prefs.tabOrder.count) { _, _ in listHeight = proxy.size.height }
        })
    }

    private func row(_ raw: Int) -> some View {
        let title = IslandTab(rawValue: raw)?.title ?? "Tab \(raw)"
        let lifted = dragging == raw
        return HStack(spacing: 10) {
            dragHandle(help: "Drag \(title) to reorder")
                .gesture(drag(raw))
            Toggle(title, isOn: Binding(get: { prefs.visibleTabs.contains(raw) }, set: { enabled in
                let tabs = enabled ? Array(Set(prefs.visibleTabs + [raw])).sorted() : prefs.visibleTabs.filter { $0 != raw }
                if !tabs.isEmpty { prefs.visibleTabs = tabs }
            })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                .disabled(prefs.visibleTabs.count == 1 && prefs.visibleTabs.contains(raw))
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 6)
        .background(prefs.color.opacity(lifted ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 7))
        .offset(y: lifted ? translation - CGFloat(applied) * pitch : 0)
        .zIndex(lifted ? 1 : 0)
        .shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: lifted ? 6 : 0, y: 2)
        .accessibilityActions {
            Button("Move up") { move(raw, by: -1) }
            Button("Move down") { move(raw, by: 1) }
        }
    }

    private func drag(_ raw: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(space))
            .onChanged { value in
                dragging = raw
                translation = value.translation.height
                let shift = Int((translation / pitch).rounded())
                if shift != applied {
                    move(raw, by: shift - applied)
                    applied = shift
                }
            }
            .onEnded { _ in
                dragging = nil
                translation = 0
                applied = 0
            }
    }

    private func move(_ raw: Int, by offset: Int) {
        guard offset != 0, let from = prefs.tabOrder.firstIndex(of: raw) else { return }
        let to = min(prefs.tabOrder.count - 1, max(0, from + offset))
        prefs.tabOrder = LayoutOrder.move(prefs.tabOrder, from: from, to: to)
    }
}

/// The grab area both lists share: a grip glyph with a hit target big enough to
/// start a drag without stealing the switch beside it.
private func dragHandle(help: String) -> some View {
    Image(systemName: "line.3.horizontal")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(width: 22, height: 24)
        .contentShape(Rectangle())
        .help(help)
        .accessibilityLabel(help)
}

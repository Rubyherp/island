import AppKit
import SwiftUI

/// The round controls that hang beside the expanded panel. They live in the
/// transparent margin the panel reserves, so the black shape keeps its width
/// and the circles read as buttons stuck to its corners.
struct CornerControls: View {
    @ObservedObject var model: IslandState
    @ObservedObject var prefs: Preferences
    let stage: CGSize
    let tint: Color

    @State private var shown = false
    @State private var hovered: CornerSlot?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(CornerSlot.allCases, id: \.rawValue) { slot in
                bubble(slot)
                    .scaleEffect(shown ? (hovered == slot ? 1.07 : 1) : 0.35)
                    .opacity(shown ? 1 : 0)
                    .position(CornerLayout.center(slot, stage: stage, topInset: model.topInset))
            }
        }
        .frame(width: stage.width, height: stage.height, alignment: .topLeading)
        .onAppear(perform: reveal)
        .onChange(of: model.presentation) { _, _ in reveal() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Panel controls")
    }

    /// The window is still growing when this view appears; the delay lets the
    /// panel land before the circles spring out of its edge.
    private func reveal() {
        guard model.presentation == .full else { shown = false; return }
        guard prefs.motionDuration > 0 else { shown = true; return }
        shown = false
        withAnimation(.spring(response: 0.34, dampingFraction: 0.74).delay(0.13)) { shown = true }
    }

    /// The bottom-left circle follows the user's shortcut choice; every other
    /// slot answers to its corner.
    private func resolved(_ slot: CornerSlot) -> CornerAction {
        CornerAction.action(for: slot, shortcutTab: prefs.cornerShortcutTab)
    }

    private func bubble(_ slot: CornerSlot) -> some View {
        let action = resolved(slot)
        let active = isActive(action)
        let galleryOpen = action == .sections && model.showingSections
        let symbol = galleryOpen ? "arrow.uturn.backward" : symbol(for: action, active: active)
        let title = galleryOpen ? "Back" : title(for: action, active: active)
        return Button { perform(action) } label: {
            ZStack {
                Circle().fill(.black)
                Circle().strokeBorder(.white.opacity(active || hovered == slot ? 0.55 : 0.16), lineWidth: 0.75)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(active ? tint : .white.opacity(0.86))
            }
            .frame(width: CornerLayout.diameter, height: CornerLayout.diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = slot } else if hovered == slot { hovered = nil }
        }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func isActive(_ action: CornerAction) -> Bool {
        switch action {
        case .sections: return model.showingSections
        case .pin: return model.pinned
        case .mixer: return model.tab == IslandTab.mixer.rawValue
        case .shortcut: return model.tab == prefs.cornerShortcutTab
        case .collapse, .settings: return false
        }
    }

    /// The section a configured bottom-left circle stands for, if any.
    private var shortcutTab: IslandTab? { IslandTab(rawValue: prefs.cornerShortcutTab) }

    private func symbol(for action: CornerAction, active: Bool) -> String {
        if action == .pin && model.pinned { return "pin.fill" }
        if action == .shortcut, let shortcutTab { return shortcutTab.icon }
        return action.symbol
    }

    private func title(for action: CornerAction, active: Bool) -> String {
        if action == .pin && model.pinned { return "Unpin Island" }
        if action == .shortcut, let shortcutTab { return shortcutTab.title }
        return action.title
    }

    private func perform(_ action: CornerAction) {
        switch action {
        case .sections:
            model.showingSections.toggle()
            model.feedback(.control)
        case .pin:
            model.pinned.toggle()
            model.feedback(.control)
        case .mixer:
            model.selectTab(IslandTab.mixer.rawValue)
            model.feedback(.control)
        case .shortcut:
            if let shortcutTab { model.selectTab(shortcutTab.rawValue) }
            model.feedback(.control)
        case .collapse:
            model.onCollapse?()
        case .settings:
            model.onSettings?()
        }
    }
}

/// Every section in one grid, including the tabs hidden from the strip. The
/// bottom-right tile opens Settings, which is where tabs are hidden or ordered.
struct SectionsGallery: View {
    @ObservedObject var model: IslandState
    let tint: Color

    @State private var hovered: Int?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: CornerLayout.gallerySpacing),
                                count: CornerLayout.galleryColumns)

    /// Sections plus the Arrange tile: what the grid actually holds.
    private var tiles: Int { model.sectionGalleryTabs.count + 1 }

    var body: some View {
        // The grid is taller than the body once there are more than eight tiles,
        // so the last row lives below the fold and the grid scrolls. The system's
        // overlay scroller appears while scrolling and then gets out of the way,
        // which points at the fold without permanently dimming the last row.
        ScrollView(.vertical) {
            LazyVGrid(columns: columns, spacing: CornerLayout.gallerySpacing) {
                ForEach(model.sectionGalleryTabs, id: \.self) { index in
                    tile(index)
                }
                settingsTile
            }
            .padding(.bottom, 2)
        }
        .scrollIndicators(.automatic)
    }

    private func tile(_ index: Int) -> some View {
        let spec = IslandTab(rawValue: index)
        let selected = model.tab == index
        return Button { model.selectTab(index) } label: {
            VStack(spacing: 7) {
                Image(systemName: spec?.icon ?? "questionmark")
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 22)
                Text(spec?.title ?? "Tab")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? .white : .white.opacity(0.75))
            .frame(maxWidth: .infinity)
            .frame(height: CornerLayout.galleryTileHeight)
            .background(selected ? Color.white.opacity(0.13) : Color.white.opacity(hovered == index ? 0.08 : 0.045),
                        in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(selected ? tint.opacity(0.65) : .white.opacity(0.05), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = index } else if hovered == index { hovered = nil }
        }
        .help("Open \(spec?.title ?? "section")")
        .accessibilityLabel(spec?.title ?? "Tab")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var settingsTile: some View {
        Button { model.settingsSection = "Layout"; model.onSettings?() } label: {
            VStack(spacing: 7) {
                Image(systemName: "gearshape").font(.system(size: 19, weight: .regular)).frame(height: 22)
                Text("Arrange").font(.system(size: 10, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.75))
            .frame(maxWidth: .infinity)
            .frame(height: CornerLayout.galleryTileHeight)
            .background(.white.opacity(hovered == -1 ? 0.08 : 0.045), in: RoundedRectangle(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.05), lineWidth: 1) }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = -1 } else if hovered == -1 { hovered = nil }
        }
        .help("Choose which sections appear, and in what order")
        .accessibilityLabel("Arrange sections")
    }
}

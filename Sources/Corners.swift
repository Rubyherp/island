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
            model.toggleSection(IslandTab.mixer.rawValue)
        case .shortcut:
            if let shortcutTab { model.toggleSection(shortcutTab.rawValue) }
        case .collapse:
            model.onCollapse?()
        case .settings:
            model.onSettings?()
        }
    }
}

extension IslandTab {
    /// One hue per section, so a tile is recognisable before you read its label.
    /// The strip stays monochrome; this is the gallery's own language, and it is
    /// what makes an on tile and an off tile impossible to confuse.
    var galleryTint: Color {
        switch self {
        case .focus: return .orange
        case .music: return .pink
        case .shelf: return .yellow
        case .calendar: return .red
        case .weather: return .teal
        case .reminders: return .green
        case .mixer: return .purple
        case .clipboard: return .indigo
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
        // A section that Layout keeps in the strip is lit in its own colour; one
        // switched off in Layout stays reachable here but reads as off, so the
        // gallery answers "which of these are on?" without a trip to Settings.
        let on = model.prefs.visibleTabs.contains(index)
        let hue = spec?.galleryTint ?? .gray
        return Button { model.selectTab(index) } label: {
            VStack(spacing: 7) {
                Image(systemName: spec?.icon ?? "questionmark")
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 22)
                    .foregroundStyle(on ? hue : .white.opacity(0.28))
                Text(spec?.title ?? "Tab")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(on ? .white.opacity(selected ? 1 : 0.82) : .white.opacity(0.3))
            }
            .frame(maxWidth: .infinity)
            .frame(height: CornerLayout.galleryTileHeight)
            .background {
                RoundedRectangle(cornerRadius: 11)
                    .fill(.white.opacity(hovered == index ? 0.05 : 0))
                    .background(
                        RoundedRectangle(cornerRadius: 11)
                            .fill(on ? hue.opacity(selected ? 0.2 : 0.11) : .white.opacity(0.02))
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(on ? (selected ? tint.opacity(0.8) : hue.opacity(0.28))
                                  : .white.opacity(0.05),
                                  lineWidth: selected ? 1.5 : 1)
            }
            .overlay(alignment: .topTrailing) { statusDot(on: on, hue: hue) }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = index } else if hovered == index { hovered = nil }
        }
        .help(on ? "Open \(spec?.title ?? "section")" : "Open \(spec?.title ?? "section") — hidden from the strip")
        .accessibilityLabel(spec?.title ?? "Tab")
        .accessibilityValue(on ? "Shown in the strip" : "Hidden from the strip")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The one mark that says whether a section is on: filled in the section's
    /// own colour when it is, a hollow ring when Layout has switched it off.
    private func statusDot(on: Bool, hue: Color) -> some View {
        Circle()
            .fill(on ? hue : Color.clear)
            .overlay { Circle().strokeBorder(.white.opacity(on ? 0.3 : 0.2), lineWidth: 1) }
            .frame(width: 6, height: 6)
            .padding(7)
            .shadow(color: on ? hue.opacity(0.7) : .clear, radius: 3)
            .accessibilityHidden(true)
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

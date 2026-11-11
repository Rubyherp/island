import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One app in the Mixer: a horizontal channel strip. Icon, name, track and
/// level each hold a fixed place across rows, so the faders line up instead of
/// stepping in and out with the length of an app name.
struct MixerRow: View {
    @ObservedObject var mixer: AppVolumeMixer
    let app: MixerApp
    let tint: Color
    /// Told which row the pointer is over, so the wheel trims that channel
    /// instead of the master volume.
    var onHover: (Bool) -> Void = { _ in }
    @State private var percent: Double
    @State private var dragging = false
    @State private var hovering = false

    init(mixer: AppVolumeMixer, app: MixerApp, tint: Color, onHover: @escaping (Bool) -> Void = { _ in }) {
        self.mixer = mixer
        self.app = app
        self.tint = tint
        self.onHover = onHover
        _percent = State(initialValue: app.percent)
    }

    private var adjusted: Bool { percent < 99.5 }
    private var isMuted: Bool { percent < 0.5 }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                mixer.toggleMute(for: app.id)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let icon = app.icon {
                            Image(nsImage: icon).resizable().scaledToFit()
                        } else {
                            Image(systemName: "app.dashed").font(.system(size: 13)).foregroundStyle(.gray)
                        }
                    }
                    .frame(width: 20, height: 20)
                    .opacity(isMuted ? 0.45 : (adjusted ? 1 : 0.9))
                    if isMuted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(.orange)
                            .padding(1.5)
                            .background(.black.opacity(0.85), in: Circle())
                            .offset(x: 2, y: 2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isMuted ? "Unmute \(app.name)" : "Mute \(app.name)")
            .accessibilityLabel(isMuted ? "Unmute \(app.name)" : "Mute \(app.name)")

            Button {
                mixer.activateApp(app)
            } label: {
                Text(app.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(isMuted ? .gray : (adjusted ? .white.opacity(0.92) : .white.opacity(0.7)))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(width: 84, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(app.name)")
            .accessibilityLabel("Open \(app.name)")

            LevelBar(
                percent: Binding(get: { percent }, set: { value in
                    percent = value
                    mixer.setLevel(value, for: app.id)
                }),
                tint: adjusted ? tint : .white.opacity(0.92)
            ) { editing in
                dragging = editing
            }
            .frame(height: 16)

            Text("\(Int(percent.rounded()))%")
                .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(adjusted ? tint : .gray)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .frame(width: 30, alignment: .trailing)

            Button {
                percent = 100
                mixer.setLevel(100, for: app.id)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.gray)
            .opacity(adjusted ? 1 : 0)
            .disabled(!adjusted)
            .help("Reset \(app.name) to 100%")
            .accessibilityLabel("Reset \(app.name) to 100%")
        }
        .padding(.horizontal, 6)
        .frame(height: 26)
        .background(.white.opacity(hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 7))
        .animation(.easeOut(duration: 0.14), value: hovering)
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onHover { inside in
            hovering = inside
            onHover(inside)
        }
        .onChange(of: app.percent) { _, value in
            if !dragging, abs(value - percent) > 0.5 {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.84)) { percent = value }
            }
        }
    }
}

/// A horizontal track with a round knob: the fill carries the level, the knob
/// gives the eye something to grab, and the whole row width is the hit area.
struct LevelBar: View {
    @Binding var percent: Double
    let tint: Color
    var onEditing: (Bool) -> Void = { _ in }
    @State private var hovering = false

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let value = min(100, max(0, percent)) / 100
            let knob: CGFloat = 13
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(hovering ? 0.17 : 0.11))
                    .frame(height: 6)
                Capsule().fill(tint)
                    .frame(width: max(6, width * value), height: 6)
                Circle().fill(.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.45), radius: 1.5, y: 0.5)
                    .offset(x: min(width - knob, max(0, width * value - knob / 2)))
            }
            .frame(width: width, height: geometry.size.height)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        onEditing(true)
                        let fraction = min(1, max(0, drag.location.x / width))
                        percent = (fraction * 100).rounded()
                    }
                    .onEnded { _ in onEditing(false) }
            )
        }
        .accessibilityLabel("Volume")
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandState
    @ObservedObject var prefs: Preferences
    @State private var shimmerOn = false
    @Namespace private var tabNamespace
    var tint: Color { prefs.color }
    var musicTint: Color { (prefs.artworkAdaptiveTint ? model.artworkTint : nil) ?? tint }
    var body: some View {
        let stage = CGSize(width: CornerLayout.stageWidth(islandWidth: prefs.fullWidth),
                           height: model.topInset + 240)
        ZStack(alignment: .top) {
            islandSurface(width: surfaceWidth, height: surfaceHeight)
            if model.presentation == .full && prefs.cornerControls {
                CornerControls(model: model, prefs: prefs, stage: stage, tint: tint)
            }
        }
        .frame(width: stage.width, height: stage.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .tint(tint)
    }

    /// Driven by the target presentation state so SwiftUI interpolates the pill
    /// at 120Hz inside the padded transparent NSPanel stage.
    private var surfaceWidth: CGFloat {
        switch model.widthPresentation {
        case .compact:
            return CompactBounce.size(restingWidth: model.compactWidth, topInset: model.topInset, bounced: model.compactBounced).width
        case .preview:
            return prefs.previewWidth
        case .full:
            return prefs.fullWidth
        }
    }

    private var surfaceHeight: CGFloat {
        switch model.presentation {
        case .compact:
            return CompactBounce.size(restingWidth: model.compactWidth, topInset: model.topInset, bounced: model.compactBounced).height
        case .preview:
            return model.topInset + 116
        case .full:
            return model.topInset + 240
        }
    }

    /// Pure vector backdrop with zero AppKit NSViews inside so CoreAnimation/RenderBox
    /// interpolates the pill shape at a locked 120Hz without main-thread layout passes.
    private func islandBackdrop(width: CGFloat, height: CGFloat) -> some View {
        let cornerRadius: CGFloat = model.expanded ? 28 : (model.compactBounced ? 18 : 15)
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: cornerRadius,
                                           bottomTrailingRadius: cornerRadius)
        let showFull = model.contentVisible && model.presentation == .full
        let earHeight = min(11, max(0, model.topInset - 2))
        let notchSpan = model.nativeNotchWidth + 32
        return ZStack(alignment: .top) {
            shape.fill(.black)
            if prefs.theme.motif == .aurora {
                AuroraGlow(theme: prefs.theme)
                    .opacity(model.presentation != .compact ? 1 : 0)
            }
            if prefs.theme.motif != .none {
                VStack(spacing: 0) {
                    LinearGradient(colors: [prefs.theme.start, prefs.theme.end, prefs.theme.start],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1.5)
                    LinearGradient(colors: [prefs.theme.start.opacity(0.22), Color.black.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 40)
                }
                .opacity(showFull ? 1 : 0)
            }
            if prefs.theme.motif == .catEars && model.hasNotch && earHeight >= 6 {
                HStack(spacing: model.nativeNotchWidth) {
                    EarCap().fill(prefs.theme.gradient).opacity(0.9)
                        .frame(width: 16, height: earHeight)
                    EarCap().fill(prefs.theme.gradient).opacity(0.9)
                        .scaleEffect(x: -1, y: 1)
                        .frame(width: 16, height: earHeight)
                }
                .frame(width: notchSpan, height: earHeight)
                .padding(.top, model.topInset - earHeight)
                .opacity(showFull ? 1 : 0)
            }
            if model.dropTarget {
                RoundedRectangle(cornerRadius: 27)
                    .stroke(tint.opacity(0.8), lineWidth: 2)
                    .padding(2)
            }
        }
        .frame(width: width, height: height, alignment: .top)
        .contentShape(shape)
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    /// Content layers stay at constant, non-animating layout frames so hosted AppKit
    /// NSSlider/NSScrollView views never resize or scale, while the outer clipShape
    /// ensures nothing ever appears outside the pill before it finishes expanding.
    private func islandSurface(width: CGFloat, height: CGFloat) -> some View {
        let cornerRadius: CGFloat = model.expanded ? 28 : (model.compactBounced ? 18 : 15)
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: cornerRadius,
                                           bottomTrailingRadius: cornerRadius)
        let showFull = model.contentVisible && model.presentation == .full
        let showPreview = model.contentVisible && model.presentation == .preview
        return ZStack(alignment: .top) {
            islandBackdrop(width: width, height: height)
            VStack(spacing: 0) {
                Color.clear.frame(height: model.topInset)
                expanded.frame(width: prefs.fullWidth - 44, height: 228, alignment: .top).padding(.horizontal, 22).padding(.bottom, 12)
            }
            .frame(width: prefs.fullWidth, height: model.topInset + 240, alignment: .top)
            .compositingGroup()
            .opacity(showFull ? 1 : 0)
            .allowsHitTesting(showFull)
            .accessibilityHidden(!showFull)
            VStack(spacing: 0) {
                previewStatusBar
                peekView.frame(width: prefs.previewWidth - 32, height: 92).padding(.horizontal, 16).padding(.vertical, 12)
            }
            .frame(width: prefs.previewWidth, height: model.topInset + 116, alignment: .top)
            .compositingGroup()
            .opacity(showPreview ? 1 : 0)
            .allowsHitTesting(showPreview)
            .accessibilityHidden(!showPreview)
            compact
                .opacity(model.expanded ? 0 : 1)
                .allowsHitTesting(!model.expanded)
                .accessibilityHidden(model.expanded)
        }
        .frame(width: width, height: height, alignment: .top)
        .clipShape(shape)
        .clipped()
        .frame(width: prefs.fullWidth, height: model.topInset + 240, alignment: .top)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $model.dropTarget) { providers in
            model.tab = 2; model.onExpand?()
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { model.addFiles([url]) } }
                }
            }
            return !providers.isEmpty
        }
    }
    var compact: some View {
        let size = CompactBounce.size(restingWidth: model.compactWidth, topInset: model.topInset, bounced: model.compactBounced)
        let wing = model.wingWidth + (model.compactBounced ? CompactBounce.widthDelta / 2 : 0)
        let itemScale: CGFloat = model.compactBounced ? 1.08 : 1.0
        let radius: CGFloat = model.compactBounced ? 18 : 15
        return ZStack {
            Button { model.onExpand?() } label: {
                Color.black.frame(width: size.width, height: size.height).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Open Island")
            if model.hasNotch && model.showsCompactActivity {
                HStack(spacing: 0) {
                    Button { model.openTab(model.compactPrimaryTab) } label: {
                        compactLeading.scaleEffect(itemScale).frame(width: wing, height: size.height).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(model.compactLabel(model.compactPrimary))
                    Color.clear.frame(width: model.nativeNotchWidth).allowsHitTesting(false)
                    Button { model.openTab(model.compactSecondaryTab) } label: {
                        compactTrailing.scaleEffect(itemScale).frame(width: wing, height: size.height).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(model.compactLabel(model.compactSecondary))
                }
            } else if !model.hasNotch {
                HStack {
                    Button { model.openTab(model.compactPrimaryTab) } label: { compactLeading.scaleEffect(itemScale).frame(width: 32, height: size.height).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(model.compactLabel(model.compactPrimary))
                    Spacer(minLength: 0)
                    Button { model.openTab(model.compactSecondaryTab) } label: { compactTrailing.scaleEffect(itemScale).frame(minWidth: 36).frame(height: size.height).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(model.compactLabel(model.compactSecondary))
                }.padding(.horizontal, 10)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
    }
    var compactLeading: some View {
        CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .leading)
    }
    var compactTrailing: some View {
        CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .trailing)
    }
    @ViewBuilder var headerDot: some View {
        switch prefs.theme.motif {
        case .catEars:
            Image(systemName: "pawprint.fill")
                .font(.system(size: 10))
                .foregroundStyle(prefs.theme.gradient)
                .frame(width: 13, height: 10)
                .accessibilityHidden(true)
        case .aurora:
            Circle().fill(tint).frame(width: 5, height: 5)
                .opacity(shimmerOn ? (prefs.theme.minOpacity ?? 0.55) : 1.0)
                .onAppear {
                    if prefs.allowsShimmer {
                        withAnimation(.easeInOut(duration: prefs.theme.period ?? 2.6).repeatForever(autoreverses: true)) {
                            shimmerOn = true
                        }
                    }
                }
                .onDisappear { shimmerOn = false }
        case .none:
            Circle().fill(tint).frame(width: 5, height: 5)
        }
    }
    var expanded: some View {
        VStack(spacing: 8) {
            header
            if model.showingSections {
                SectionsGallery(model: model, tint: tint)
                    .frame(height: 196)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                if model.showsTabStrip {
                    tabStrip.frame(height: 40)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                bodyContent
                    .id(model.tab)
                    .frame(height: model.showsTabStrip ? 110 : 158)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                controlStrip.frame(height: 24)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if (model.showingAwakeMenu || model.showingOutputMenu) && !model.showingSections {
                ZStack(alignment: .bottomTrailing) {
                    Color.white.opacity(0.001)
                        .padding(.bottom, 28)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                                model.showingAwakeMenu = false
                                model.showingOutputMenu = false
                            }
                        }
                    if model.showingAwakeMenu {
                        KeepAwakeDropdown(model: model, tint: tint)
                            .padding(.bottom, 30)
                    } else if model.showingOutputMenu {
                        AudioOutputDropdown(outputs: model.audioOutputs, model: model, tint: tint)
                            .padding(.bottom, 30)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottomTrailing)))
            }
        }
    }
    var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) { headerDot; Text("ISLAND").font(.system(size: 10, weight: .bold)).tracking(2.6) }
            Spacer()
            if model.session.hasActivity && model.tab != 0 {
                Button { model.openTab(0) } label: {
                    Label(model.clock, systemImage: "timer").font(.system(size: 10)).monospacedDigit().foregroundStyle(tint)
                }.buttonStyle(.plain).help("Open focus timer")
            }
            if !model.gestureHint.isEmpty {
                Text(model.gestureHint).font(.system(size: 10, weight: .medium)).foregroundStyle(tint).lineLimit(1)
            }
            if prefs.showBattery && model.hasBattery {
                Label("\(model.battery)%", systemImage: model.charging ? "battery.100percent.bolt" : "battery.75percent")
                    .font(.system(size: 10)).foregroundStyle(.gray)
            }
            iconButton("minus.rectangle", title: "Show small preview") { model.onPreview?() }
            // Pin, Settings and Collapse move to the corner controls when those are on.
            if !prefs.cornerControls {
                iconButton(model.pinned ? "pin.fill" : "pin", title: model.pinned ? "Unpin Island" : "Pin Island open", color: model.pinned ? tint : .gray) { model.pinned.toggle() }
                iconButton("gearshape", title: "Settings") { model.onSettings?() }
                iconButton("chevron.up", title: "Collapse Island") { model.onCollapse?() }
            }
        }.frame(height: 24)
            .overlay(alignment: .bottom) {
                if prefs.theme.motif == .catEars && model.presentation == .full {
                    WhiskerDivider(theme: prefs.theme).allowsHitTesting(false)
                }
            }
    }
    var tabStrip: some View {
        HStack(spacing: 3) {
            ForEach(model.displayTabs, id: \.self) { index in
                let spec = IslandTab(rawValue: index)
                tab(spec?.title ?? "Tab", icon: spec?.icon ?? "questionmark", index: index)
            }
        }.padding(3).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
    }
    @ViewBuilder var bodyContent: some View {
        switch model.tab {
        case 1: mediaView
        case 2: shelfView
        case 4: calendarView
        case 5: weatherView
        case 6: remindersView
        case 7: mixerView
        case 9: downloadsView
        case 10: screenshotsView
        case 8: clipboardView
        default: focusView
        }
    }
    func iconButton(_ icon: String, title: String, color: Color = .gray, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(color).frame(width: 23, height: 23).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
    func tab(_ title: String, icon: String, index: Int) -> some View {
        let selected = model.tab == index
        let hovered = model.hoveredTab == index
        let tabs = model.displayTabs.count
        let labelSize: CGFloat = tabs > 6 ? 9.5 : (tabs > 5 ? 10.5 : 12)
        return Button { model.selectTab(index) } label: {
            Label(title, systemImage: icon).font(.system(size: labelSize, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 40)
                .foregroundStyle(selected ? .white : (hovered ? tint : .gray))
                .background {
                    ZStack {
                        if selected {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(Color.white.opacity(0.14))
                                .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                        } else if hovered {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(tint.opacity(0.12))
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if hovered {
                        Capsule().fill(tint).frame(width: 22, height: 2).padding(.bottom, 3)
                            .transition(.opacity.combined(with: .scale(scale: 0.7)))
                    }
                }
                .animation(.easeOut(duration: 0.14), value: hovered)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { model.hoverTab(index, inside: $0) }
            .help(prefs.hoverTabs ? "Hover to switch to \(title), or click" : "Open \(title)")
    }
    var focusView: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(.white.opacity(0.08), lineWidth: 4)
                Circle().trim(from: 0, to: model.session.progress)
                    .stroke(prefs.theme.gradient, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: model.session.progress)
                VStack(spacing: 6) {
                    Text(model.clock).font(.system(size: 25, weight: .light, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text(model.session.isBreak ? "ON A BREAK" : (model.session.running ? "IN THE FLOW" : "YOUR TIME"))
                        .font(.system(size: 8, weight: .semibold)).tracking(1.6)
                        .foregroundStyle(model.session.isBreak ? tint : .gray)
                }
            }.frame(width: 100, height: 100)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.session.remaining == 0 ? "Nicely done." : (model.session.isBreak ? "Recharge a moment." : "A little more focus."))
                    .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if let activeTask = model.activeFocusReminder, !model.session.isBreak {
                    HStack(spacing: 5) {
                        Button { model.completeReminder(activeTask) } label: {
                            Image(systemName: "circle")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(tint)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Mark “\(activeTask.displayTitle)” complete")
                        Button { model.cycleFocusTask() } label: {
                            Text(activeTask.displayTitle)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Click to cycle focus task")
                    }
                } else {
                    Text(model.session.remaining == 0 ? "Take a breath." : (model.session.isBreak ? "Step away from the screen." : "Make room for one thing."))
                        .font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Button { model.toggleTimer() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.session.running ? "pause.fill" : "play.fill")
                            Text(model.session.running ? "Pause" : "Start")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                            .font(.system(size: 11, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(prefs.theme.gradient, in: Capsule()).foregroundStyle(.black)
                    }.buttonStyle(.plain)
                    if model.session.remaining == 0 && !model.session.isBreak {
                        Button { model.startBreak(5) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "cup.and.saucer.fill")
                                Text("5m Break")
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                                .font(.system(size: 10, weight: .semibold))
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8).padding(.vertical, 8)
                                .background(tint.opacity(0.16), in: Capsule())
                                .foregroundStyle(tint)
                        }
                        .buttonStyle(.plain)
                        .help("Start a 5-minute break")
                    }
                    iconButton("arrow.counterclockwise", title: "Reset timer") { model.resetTimer() }
                }
                Text("\(model.completed) sessions done").font(.system(size: 9)).foregroundStyle(.gray)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 4) {
                HStack {
                    Text("PRESETS").font(.system(size: 7, weight: .semibold)).tracking(1).foregroundStyle(.gray)
                    Spacer()
                    Button { model.settingsSection = "Focus & Shelf"; model.onSettings?() } label: {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 9)).frame(width: 20, height: 16).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(.gray).help("Edit focus presets").accessibilityLabel("Edit focus presets")
                }
                ForEach(prefs.focusPresets) { preset in
                    Button { model.resetTimer(preset.minutes) } label: {
                        HStack(spacing: 4) {
                            Text(preset.validated.name).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(preset.minutes)m").monospacedDigit()
                        }.font(.system(size: 9, weight: .medium)).padding(.horizontal, 8).frame(height: 25)
                            .foregroundStyle(model.session.duration == preset.minutes * 60 ? tint : .white.opacity(0.65))
                            .background(model.session.duration == preset.minutes * 60 ? tint.opacity(0.13) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Set timer to \(preset.minutes) minutes").accessibilityLabel("\(preset.validated.name), \(preset.minutes) minutes")
                }
            }.frame(width: 108)
        }
    }
    var mediaView: some View {
        VStack(spacing: 3) {
            HStack(spacing: 12) {
                playerArtwork(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Button { model.openPlayer() } label: { Text(model.track).font(.system(size: 13, weight: .semibold)).lineLimit(1) }
                            .buttonStyle(.plain).help("Open \(model.playerDisplayName)")
                        Spacer(minLength: 0)
                        favoriteButton
                    }.frame(height: 20)
                    Text(model.artist).font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
                    HStack(spacing: 7) {
                        iconButton("shuffle", title: "Toggle shuffle", color: model.playback.shuffle == true ? tint : .gray) { model.toggleShuffle() }.disabled(model.playback.shuffle == nil)
                        iconButton("gobackward.15", title: "Back 15 seconds") { model.jump(-15) }.disabled(!model.canSeek)
                        iconButton("backward.fill", title: "Previous track", color: .white) { model.media("previous track") }
                        iconButton(model.playing ? "pause.fill" : "play.fill", title: "Play or pause", color: .white) { model.media("playpause") }
                        iconButton("forward.fill", title: "Next track", color: .white) { model.media("next track") }
                        iconButton("goforward.15", title: "Forward 15 seconds") { model.jump(15) }.disabled(!model.canSeek)
                        iconButton(model.playback.repeatMode == "one" ? "repeat.1" : "repeat", title: "Repeat: \(model.playback.repeatMode ?? "unavailable")", color: model.playback.repeatMode != nil && model.playback.repeatMode != "off" ? tint : .gray) { model.cycleRepeat() }.disabled(model.playback.repeatMode == nil)
                    }.disabled(model.player.isEmpty || model.mediaError)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if prefs.visualizerStyle != "Off" {
                    PlaybackVisualizer(style: prefs.visualizerStyle, playing: model.playing,
                        visible: model.presentation == .full && model.contentVisible && model.tab == 1,
                        reduceMotion: prefs.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                        color: musicTint, spectrum: model.spectrum).frame(width: 44, height: 44)
                }
            }.frame(height: 70)
            MusicTimeline(model: model).frame(height: 19)
            HStack {
                Text(model.album).lineLimit(1)
                Spacer()
                if model.mediaError { Button("Retry") { model.mediaError = false; model.requestMediaRefresh() }.buttonStyle(.plain).foregroundStyle(tint) }
                Button { model.openPlayer() } label: {
                    HStack(spacing: 4) {
                        if let icon = model.playerIcon { Image(nsImage: icon).resizable().frame(width: 12, height: 12) }
                        Text(model.playerDisplayName)
                        Image(systemName: "arrow.up.right").font(.system(size: 7))
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("Open \(model.playerDisplayName)").accessibilityLabel("Open \(model.playerDisplayName)")
            }.font(.system(size: 8)).foregroundStyle(.gray)
        }
    }
    func coverArt(size: CGFloat) -> some View {
        IslandCoverArt(model: model, tint: tint, size: size)
    }
    var shelfView: some View {
        ZStack {
            VStack(spacing: 9) {
                if model.files.isEmpty && !model.dropTarget && !model.airDropTarget {
                    HStack(spacing: 10) {
                        Button { model.chooseFiles() } label: {
                            VStack(spacing: 7) {
                                Image(systemName: "tray.and.arrow.down").font(.system(size: 22)).foregroundStyle(tint)
                                Text("Keep it within reach.").font(.system(size: 13, weight: .medium))
                                Text("Drop files here or click to browse.").font(.system(size: 10)).foregroundStyle(.gray)
                            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        airDropZone(compact: true)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            ForEach(model.files, id: \.self) { url in
                                HStack(spacing: 9) {
                                    HStack(spacing: 9) {
                                        ShelfThumbnailView(url: url)
                                        Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                        if model.shelfSelection.contains(url) { Image(systemName: "checkmark.circle.fill").foregroundStyle(tint) }
                                    }.contentShape(Rectangle())
                                        .onTapGesture(count: 2) {
                                            model.selectFile(url, modifiers: [])
                                            model.openFile(url)
                                        }
                                        .onTapGesture { model.selectFile(url) }
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel(url.lastPathComponent)
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityAction { model.selectFile(url) }
                                        .accessibilityAction(named: Text("Open")) { model.openFile(url) }
                                        .help("Click to select · Double-click to open · Command-click to add · Shift-click for a range · Space to preview")
                                    iconButton("arrow.up.forward.square", title: "Open \(url.lastPathComponent)") { model.openFile(url) }
                                    iconButton("magnifyingglass", title: "Reveal \(url.lastPathComponent)") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                    iconButton("xmark", title: "Remove \(url.lastPathComponent)") { model.removeFile(url) }
                                }.padding(4).background(model.shelfSelection.contains(url) ? tint.opacity(0.13) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .contentShape(Rectangle())
                    HStack(spacing: 8) {
                        Text(model.notice.isEmpty ? model.shelfSummaryText : model.notice)
                            .font(.system(size: 9)).foregroundStyle(.gray).lineLimit(1)
                        Spacer(minLength: 2)
                        Button("Preview") { model.previewSelection() }.disabled(model.files.isEmpty).help("Space to preview selected files")
                        Button("Copy") { model.copySelectionToPasteboard() }.disabled(model.files.isEmpty).help("Copy files to clipboard (⌘C)")
                        Button("Zip") { model.archiveSelection() }.disabled(model.files.isEmpty).help("Create a .zip archive in Finder")
                        ShelfAirDropButton(model: model).frame(width: 73, height: 22)
                        Button("Remove") { model.removeSelection() }.disabled(model.shelfSelection.isEmpty)
                        Button("Add") { model.chooseFiles() }.foregroundStyle(tint)
                    }.buttonStyle(.plain).font(.system(size: 10))
                }
            }
            if model.dropTarget || model.airDropTarget {
                HStack(spacing: 10) {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 22, weight: .semibold)).foregroundStyle(tint)
                        Text("Drop to Shelf").font(.system(size: 12, weight: .semibold))
                        Text("Keep files handy in the notch").font(.system(size: 9.5)).foregroundStyle(.gray)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(tint.opacity(model.dropTarget && !model.airDropTarget ? 0.18 : 0.08),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.65), lineWidth: 1.5))
                    airDropZone(compact: false)
                }
                .padding(2)
                .background(.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 14))
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
    }

    private func airDropZone(compact: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "airdrop")
                .font(.system(size: compact ? 20 : 22, weight: .semibold))
                .foregroundStyle(model.airDropTarget ? .white : tint)
            Text("AirDrop").font(.system(size: compact ? 11.5 : 12, weight: .semibold))
            Text("Drop to share")
                .font(.system(size: 9.5))
                .foregroundStyle(model.airDropTarget ? .white.opacity(0.85) : .gray)
        }
        .frame(width: compact ? 118 : 150)
        .frame(maxHeight: .infinity)
        .background(model.airDropTarget ? tint.opacity(0.32) : .white.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(model.airDropTarget ? tint : .white.opacity(0.12),
                          lineWidth: model.airDropTarget ? 1.5 : 1))
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $model.airDropTarget) { providers in
            let lock = NSLock()
            var dropped: [URL] = []
            let group = DispatchGroup()
            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        lock.lock(); dropped.append(url); lock.unlock()
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                if !dropped.isEmpty { model.airDropFiles(dropped) }
            }
            return !providers.isEmpty
        }
        .accessibilityLabel("Drop files to send via AirDrop")
    }
    var calendarView: some View {
        CalendarTabView(access: model.calendarAccess,
                        events: model.visibleCalendarEvents.isEmpty ? model.upcomingEvents : model.visibleCalendarEvents,
                        hasSelectedCalendars: model.hasVisibleCalendar,
                        scope: $model.calendarScope,
                        tint: tint,
                        onRequest: { model.requestCalendarAccess() },
                        onOpenSettings: { model.openPrivacyPane(PrivacyPane.calendars) },
                        onOpenCalendar: { model.openCalendar() },
                        onOpenEvent: { model.openCalendarEvent($0) },
                        onJoin: { model.openMeeting($0) },
                        onAddEvent: { model.addCalendarEvent($0) })
    }
    var weatherView: some View {
        WeatherTabView(snapshot: model.weather,
                       status: model.weatherStatus,
                       unit: WeatherUnit(rawValue: prefs.weatherUnit) ?? .celsius,
                       tint: tint,
                       onSettings: { model.settingsSection = "Weather"; model.onSettings?() },
                       onRefresh: { model.refreshWeather(force: true) },
                       onToggleUnit: { model.toggleWeatherUnit() })
    }
    var mixerView: some View {
        Group {
            if model.mixer.apps.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "speaker.slash").font(.system(size: 18)).foregroundStyle(.gray)
                    Text(model.mixer.status.isEmpty ? "No app is playing sound" : model.mixer.status)
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                    Text("Play something, then pull a row below 100%.")
                        .font(.system(size: 9)).foregroundStyle(.gray)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // One row per source. Icon, name, track and level each keep a
                // fixed width, so every track starts and ends on the same line.
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(model.mixer.apps) { app in
                            MixerRow(mixer: model.mixer, app: app, tint: tint) { inside in
                                // The row under the pointer is the one the wheel
                                // trims; the panel never turns it into master volume.
                                if inside { model.hoveredMixerApp = app.id }
                                else if model.hoveredMixerApp == app.id { model.hoveredMixerApp = nil }
                            }
                        }
                    }
                    .padding(.vertical, 1)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .contentShape(Rectangle())
            }
        }
    }
    /// Transfers in flight and recently landed downloads.
    var downloadsView: some View {
        Group {
            if model.downloads.isEmpty && model.completedDownloads.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "arrow.down.circle").font(.system(size: 18)).foregroundStyle(.gray)
                    Text("Nothing downloading").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                    Text("Start a download in any browser; it shows up here.").font(.system(size: 9)).foregroundStyle(.gray)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 5) {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 4) {
                            ForEach(model.downloads) { item in
                                DownloadRow(item: item, tint: tint)
                            }
                            ForEach(model.completedDownloads) { finished in
                                CompletedDownloadRow(
                                    item: finished,
                                    tint: tint,
                                    inShelf: model.files.contains(finished.url),
                                    onPreview: { model.onShelfPreview?([finished.url]) },
                                    onOpen: { model.openFile(finished.url) },
                                    onAirDrop: { model.airDropFiles([finished.url]) },
                                    onAddToShelf: { model.addFiles([finished.url]) },
                                    onReveal: { NSWorkspace.shared.activateFileViewerSelecting([finished.url]) },
                                    onRemove: { model.removeCompletedDownload(finished.id) }
                                )
                            }
                        }
                        .padding(.vertical, 1)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .contentShape(Rectangle())
                    if !model.completedDownloads.isEmpty {
                        HStack(spacing: 8) {
                            Text("\(model.completedDownloads.count) finished")
                                .font(.system(size: 9)).foregroundStyle(.gray)
                            Spacer(minLength: 2)
                            Toggle("Auto-shelf", isOn: $prefs.downloadsAutoShelf)
                                .toggleStyle(.checkbox)
                                .controlSize(.mini)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.gray)
                            Button("Clear finished") { model.clearCompletedDownloads() }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(tint)
                        }
                    }
                }
            }
        }
    }
    var screenshotsView: some View {
        ScreenshotsTabView(store: model.screenshots,
                           tint: tint,
                           onPreview: { model.onPreviewImage?($0) })
    }
    var clipboardView: some View {
        ClipboardTabView(store: model.clipboard,
                         recording: model.prefs.clipboardHistory,
                         tint: tint,
                         onToggle: { model.toggleClipboardHistory() },
                         onSelect: { model.selectClipboardEntry($0) },
                         onPreview: { model.onPreviewImage?($0) },
                         onFocusInput: { model.onTextInputFocus?() },
                         focusRevision: model.searchFocusRevision)
    }
    var remindersView: some View {
        RemindersTabView(access: model.reminderAccess,
                         reminders: model.reminders,
                         error: model.reminderError,
                         tint: tint,
                         onRequest: { model.requestReminderAccess() },
                         onOpenSettings: { model.openPrivacyPane(PrivacyPane.reminders) },
                         onOpenReminders: { model.openReminders() },
                         onComplete: { model.completeReminder($0) },
                         onUndo: { model.undoCompleteReminder($0) },
                         onSnooze: { model.rescheduleReminder($0, to: $1) },
                         onHold: { model.interacting = $0 },
                         onAdd: { model.addReminder($0, due: $1, repeats: $2) },
                         onFocusInput: { model.onTextInputFocus?() },
                         focusRevision: model.searchFocusRevision)
    }
}

/// One transfer: name, a bar that moves even when the server never said how big
/// the file is, and the numbers beside it. No controls — cancelling is the
/// browser's job, and a second place to cancel invites a race.
struct DownloadRow: View {
    let item: DownloadItem
    let tint: Color

    private var fraction: Double? { DownloadRules.fraction(bytes: item.bytes, total: item.total) }
    private var percent: String? { DownloadRules.percentText(bytes: item.bytes, total: item.total) }
    private var speed: String? { DownloadRules.speedText(item.speed) }
    private var eta: String? { DownloadRules.etaText(bytes: item.bytes, total: item.total, speed: item.speed) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 13)).foregroundStyle(tint).frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1).truncationMode(.middle)
                DownloadBar(fraction: fraction, tint: tint)
                    .frame(height: 4)
            }

            VStack(alignment: .trailing, spacing: 2) {
                Text(percent ?? DownloadRules.bytesText(item.bytes))
                    .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                    .foregroundStyle(percent == nil ? .white.opacity(0.75) : tint)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                Text([speed, eta].compactMap { $0 }.joined(separator: " · ").isEmpty
                     ? (percent == nil ? "downloading" : DownloadRules.bytesText(item.bytes))
                     : [speed, eta].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 8.5)).monospacedDigit().foregroundStyle(.gray)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            .frame(width: 78, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .frame(height: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityValue(percent.map { "\($0) downloaded" } ?? DownloadRules.bytesText(item.bytes))
    }
}

struct CompletedDownloadRow: View {
    let item: CompletedDownload
    let tint: Color
    let inShelf: Bool
    let onPreview: () -> Void
    let onOpen: () -> Void
    let onAirDrop: () -> Void
    let onAddToShelf: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onPreview) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13)).foregroundStyle(tint).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1).truncationMode(.middle)
                        Text("\(DownloadRules.bytesText(item.bytes)) · Completed")
                            .font(.system(size: 8.5)).monospacedDigit().foregroundStyle(.gray)
                    }
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click to Quick Look preview · Drag to move")

            Button(action: onOpen) {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.gray)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(item.name)")
            .accessibilityLabel("Open \(item.name)")

            Button(action: onAirDrop) {
                Image(systemName: "airdrop")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.gray)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Send \(item.name) with AirDrop")
            .accessibilityLabel("Send \(item.name) with AirDrop")

            Button(action: onAddToShelf) {
                Image(systemName: inShelf ? "checkmark.rectangle.stack.fill" : "plus.rectangle.on.folder")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(inShelf ? tint : .gray)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(inShelf)
            .help(inShelf ? "Already in Shelf" : "Add \(item.name) to Shelf")
            .accessibilityLabel(inShelf ? "Already in Shelf" : "Add \(item.name) to Shelf")

            Button(action: onReveal) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.gray)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Reveal \(item.name) in Finder")
            .accessibilityLabel("Reveal \(item.name) in Finder")

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.gray)
                    .frame(width: 18, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss \(item.name)")
            .accessibilityLabel("Dismiss \(item.name)")
        }
        .padding(.horizontal, 6)
        .frame(height: 29)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
    }
}

/// The track. With a known total it fills; without one it carries a short
/// travelling segment, because a 0% bar that never moves reads as stalled.
struct DownloadBar: View {
    let fraction: Double?
    let tint: Color
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                if let fraction {
                    Capsule().fill(tint).frame(width: max(4, width * fraction))
                        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: fraction)
                } else {
                    Capsule().fill(tint.opacity(0.8))
                        .frame(width: max(10, width * 0.28))
                        .offset(x: phase * (width * 0.72))
                        .onAppear {
                            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) {
                                phase = 1
                            }
                        }
                }
            }
        }
    }
}

/// Everything copied lately, newest first, with pins kept at the top. Off until
/// the user says otherwise: the pasteboard often holds the most private text on
/// the Mac, so nothing is recorded by default and nothing leaves the machine.
struct ClipboardTabView: View {
    @ObservedObject var store: ClipboardStore
    let recording: Bool
    let tint: Color
    let onToggle: () -> Void
    var onSelect: ((ClipboardEntry) -> Void)? = nil
    var onPreview: ((URL) -> Void)? = nil
    var onFocusInput: (() -> Void)? = nil
    var focusRevision: Int = 0

    @State private var copied: UUID?
    @State private var query = ""
    @State private var selectedID: UUID?
    @FocusState private var filterFocused: Bool

    private var entries: [ClipboardEntry] { store.entries }
    private var visibleEntries: [ClipboardEntry] { ClipboardRules.filtered(entries, query: query) }

    var body: some View {
        VStack(spacing: 6) {
            if !recording {
                VStack(spacing: 9) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 26)).foregroundStyle(tint)
                    Text("Keep what you copy.").font(.system(size: 15, weight: .medium))
                    Text("History stays on this Mac — a file in Application Support, nothing sent anywhere.")
                        .font(.system(size: 10)).foregroundStyle(.gray).multilineTextAlignment(.center)
                    Button("Turn on clipboard history", action: onToggle).buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 22)).foregroundStyle(.gray)
                    Text("Copy something to start.").font(.system(size: 13, weight: .medium))
                    Text("Recording. Anything you copy appears here.").font(.system(size: 9)).foregroundStyle(.gray)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                filterBar
                if visibleEntries.isEmpty {
                    VStack(spacing: 4) {
                        Text("No matches for “\(query)”").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                        Text("Try a shorter keyword.").font(.system(size: 9)).foregroundStyle(.gray)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // Ticked so "4m ago" ages while the panel is open instead of
                    // freezing at whatever it said when the list was drawn.
                    TimelineView(.periodic(from: .now, by: 20)) { _ in
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(visibleEntries) { entry in
                                    row(entry)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .background(Color.white.opacity(0.001))
                            .contentShape(Rectangle())
                        }
                        .contentShape(Rectangle())
                    }
                }
                HStack(spacing: 6) {
                    Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "\(entries.count) kept"
                         : "\(visibleEntries.count) of \(entries.count)")
                        .font(.system(size: 9)).foregroundStyle(.gray)
                    Spacer(minLength: 2)
                    Button("Clear", action: store.clear).font(.system(size: 10))
                    Button("Off", action: onToggle).font(.system(size: 10)).foregroundStyle(.gray)
                }.buttonStyle(.plain)
            }
        }
        .onKeyPress(.downArrow) {
            guard recording, !visibleEntries.isEmpty else { return .ignored }
            selectedID = ClipboardRules.movedSelection(current: selectedID, in: visibleEntries, delta: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard recording, !visibleEntries.isEmpty else { return .ignored }
            selectedID = ClipboardRules.movedSelection(current: selectedID, in: visibleEntries, delta: -1)
            return .handled
        }
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.gray)
            TextField("Filter clipboard…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 10.5))
                .focused($filterFocused)
                .onSubmit {
                    if let chosen = visibleEntries.first(where: { $0.id == selectedID }) ?? visibleEntries.first {
                        copy(chosen)
                    }
                }
                .simultaneousGesture(TapGesture().onEnded { onFocusInput?() })
                .accessibilityLabel("Filter clipboard")
            if !query.isEmpty {
                Button {
                    query = ""
                    selectedID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 21)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        .onChange(of: query) { _, _ in
            selectedID = visibleEntries.first?.id
        }
        .onChange(of: focusRevision) { _, _ in
            filterFocused = true
        }
    }

    private func row(_ entry: ClipboardEntry) -> some View {
        let hexSwatch = entry.isImage ? nil : ClipboardRules.detectedHexColor(in: entry.text)
        let webURL = entry.isImage ? nil : ClipboardRules.detectedURL(in: entry.text)
        let imageURL = store.imageURL(for: entry)
        return HStack(spacing: 7) {
            HStack(spacing: 6) {
                if let imageURL {
                    ClipboardThumb(url: imageURL)
                } else if let swatch = hexSwatch {
                    RoundedRectangle(cornerRadius: 3.5)
                        .fill(Color(red: swatch.r, green: swatch.g, blue: swatch.b))
                        .frame(width: 12, height: 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3.5)
                                .strokeBorder(.white.opacity(0.25), lineWidth: 0.75)
                        )
                        .help(swatch.hex)
                }
                Text(entry.preview)
                    .font(.system(size: 10.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
                .contentShape(Rectangle())
                .onTapGesture { copy(entry) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.preview)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { copy(entry) }
                .help("Click to copy")

            if copied == entry.id {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)
            } else {
                Text(stamp(entry.date)).font(.system(size: 8.5)).foregroundStyle(.gray)
                    .fixedSize()
            }

            if let imageURL {
                Button {
                    onPreview?(imageURL)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 9.5, weight: .semibold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.gray)
                .help("Quick Look \(entry.preview)")
                .accessibilityLabel("Quick Look \(entry.preview)")
            }

            if let webURL {
                Button {
                    NSWorkspace.shared.open(webURL)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 9.5, weight: .semibold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(tint)
                .help("Open \(webURL.host ?? "link")")
                .accessibilityLabel("Open link")
            }

            Button { store.togglePin(entry) } label: {
                Image(systemName: entry.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 9, weight: .semibold)).frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(entry.pinned ? tint : .gray)
            .help(entry.pinned ? "Unpin" : "Pin to the top")
            .accessibilityLabel(entry.pinned ? "Unpin" : "Pin to the top")

            Button { store.remove(entry) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    .frame(width: 14, height: 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.gray)
            .help("Delete")
            .accessibilityLabel("Delete")
        }
        .padding(.horizontal, 6)
        .frame(height: 26)
        .background(selectedID == entry.id ? tint.opacity(0.16) : (entry.pinned ? tint.opacity(0.10) : .white.opacity(0.05)), in: RoundedRectangle(cornerRadius: 7))
        .onHover { inside in
            if inside { selectedID = entry.id }
            else if selectedID == entry.id { selectedID = nil }
        }
        .modifier(ClipboardImageDrag(url: imageURL))
    }

    /// Copying shows a tick in place of the age for a moment: the pasteboard
    /// changing is invisible from here, so the row has to say it happened.
    private func copy(_ entry: ClipboardEntry) {
        if let onSelect {
            onSelect(entry)
        } else {
            store.copy(entry)
        }
        copied = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copied == entry.id { copied = nil }
        }
    }

    private func stamp(_ date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))h ago" }
        return "\(Int(seconds / 86_400))d ago"
    }
}

/// Only a picture row is draggable. A text row dragged out hands the receiver nothing,
/// and a provider built from a URL that is no longer on disk drags an empty file, so
/// text stays click-to-copy and the drag is attached only when there is a file.
struct ClipboardImageDrag: ViewModifier {
    let url: URL?

    func body(content: Content) -> some View {
        if let url {
            content.onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        } else {
            content
        }
    }
}

/// A 34×24 picture for an image entry, loaded once from the history folder.
struct ClipboardThumb: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(.gray)
            }
        }
        .frame(width: 34, height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.12), lineWidth: 0.5) }
        .onAppear { image = NSImage(contentsOf: url) }
        .accessibilityHidden(true)
    }
}

/// The section that lists what macOS saved for you. Off until asked, because reading a folder is
/// the person's decision — the button in the empty state is the whole permission story.
struct ScreenshotsTabView: View {
    @ObservedObject var store: ScreenshotStore
    let tint: Color
    var onPreview: ((URL) -> Void)? = nil

    @State private var hovered: String?
    @State private var copied: String?

    private var shortFolder: String {
        let path = store.folder.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    var body: some View {
        VStack(spacing: 5) {
            switch store.access {
            case .off: intro
            case .denied: denied
            case .ready:
                if store.items.isEmpty { empty } else { list }
            }
        }
        .onAppear { store.start() }
        .onDisappear { store.stop() }
    }

    private var intro: some View {
        VStack(spacing: 7) {
            Image(systemName: "camera.viewfinder").font(.system(size: 22)).foregroundStyle(tint)
            Text("Keep track of your screenshots.").font(.system(size: 13, weight: .medium))
            Text("Island lists the pictures macOS saves — files named “Screenshot” — and keeps the list on this Mac.")
                .font(.system(size: 9)).foregroundStyle(.gray).multilineTextAlignment(.center).lineLimit(2)
            Text(shortFolder).font(.system(size: 8)).foregroundStyle(.white.opacity(0.35)).lineLimit(1)
            Button("Show my screenshots") { store.turnOn() }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .help("Read \(shortFolder). macOS may ask once for access.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 18)
    }

    private var denied: some View {
        VStack(spacing: 7) {
            Image(systemName: "lock").font(.system(size: 20)).foregroundStyle(.gray)
            Text("macOS won't hand over \(shortFolder).").font(.system(size: 12, weight: .medium)).lineLimit(1)
            Text("Allow Island in System Settings → Privacy & Security → Files and Folders, then try again.")
                .font(.system(size: 9)).foregroundStyle(.gray).multilineTextAlignment(.center).lineLimit(2)
            Button("Try again") { store.retry() }
                .buttonStyle(.plain).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 18)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "camera.viewfinder").font(.system(size: 20)).foregroundStyle(.gray)
            Text("No screenshots yet.").font(.system(size: 12, weight: .medium))
            Text("New ones appear here as you take them.").font(.system(size: 9)).foregroundStyle(.gray)
            Button("Show \(shortFolder)") { store.reveal() }
                .buttonStyle(.plain).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        VStack(spacing: 3) {
            HStack(spacing: 6) {
                Text("SCREENSHOTS").font(.system(size: 8, weight: .semibold)).tracking(1.4).foregroundStyle(.gray)
                if store.todayCount > 0 {
                    Text("\(store.todayCount) TODAY")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Spacer()
                Button { store.reveal() } label: {
                    Image(systemName: "folder").font(.system(size: 9.5, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(.gray)
                .help("Show in Finder").accessibilityLabel("Show screenshots in Finder")
            }
            .padding(.horizontal, 2)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.items) { item in row(item) }
                }
                .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
    }

    private func detail(_ item: ScreenshotItem) -> String {
        [ScreenshotRules.dimsText(width: item.width, height: item.height),
         ScreenshotRules.sizeText(item.bytes)]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func row(_ item: ScreenshotItem) -> some View {
        let stamp = ScreenshotRules.stamp(item.taken, now: Date())
        return HStack(spacing: 7) {
            ClipboardThumb(url: item.url)
            VStack(alignment: .leading, spacing: 1) {
                Text(stamp).font(.system(size: 10.5)).lineLimit(1)
                Text(detail(item)).font(.system(size: 8)).foregroundStyle(.gray).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { copyItem(item) } label: {
                Image(systemName: copied == item.id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(copied == item.id ? tint : Color.gray)
                    .frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy screenshot").accessibilityLabel("Copy screenshot")
            Button { onPreview?(item.url) } label: {
                Image(systemName: "eye").font(.system(size: 9.5, weight: .semibold))
                    .frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.gray)
            .help("Quick Look").accessibilityLabel("Preview screenshot")
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .background(hovered == item.id ? Color.white.opacity(0.07) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { store.open(item) }
        .onHover { inside in
            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
        }
        .modifier(ClipboardImageDrag(url: item.url))
        .help("Open \(item.id)")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(stamp), \(detail(item))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.open(item) }
    }

    /// A copy is silent by nature, so the button says it happened: a tick for a moment, then back.
    private func copyItem(_ item: ScreenshotItem) {
        guard store.copy(item) else { return }
        copied = item.id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if copied == item.id { copied = nil }
        }
    }
}


/// Album artwork at a given size, shared by the panel's header and the compact wings so a second
/// display's island shows the same picture, not an approximation of it.
struct IslandCoverArt: View {
    @ObservedObject var model: IslandState
    let tint: Color
    let size: CGFloat

    var body: some View {
        Group {
            if let artwork = model.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else if let icon = model.playerIcon {
                Image(nsImage: icon).resizable().scaledToFit().padding(4)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(tint)
            }
        }.frame(width: size, height: size)
            .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: size * 0.18))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.18))
            .accessibilityLabel(model.artwork == nil ? "Music player icon" : "Album artwork for \(model.album)")
    }
}

/// The two wings of the compact island. Extracted so the mirrors on other displays draw exactly
/// what the active display draws, instead of a second implementation that drifts.
struct CompactWingView: View {
    enum Side { case leading, trailing }
    @ObservedObject var model: IslandState
    @ObservedObject var prefs: Preferences
    let tint: Color
    let musicTint: Color
    let side: Side

    var body: some View {
        switch side {
        case .leading: leading
        case .trailing: trailing
        }
    }

    @ViewBuilder var leading: some View {
        if model.playing { IslandCoverArt(model: model, tint: tint, size: 22) }
        else if model.session.running {
            Image(systemName: "timer").font(.system(size: 12, weight: .medium)).foregroundStyle(tint).frame(width: 25)
        } else if model.showsCalendarActivity {
            Image(systemName: "calendar").font(.system(size: 12, weight: .medium))
                .foregroundStyle(model.calendarUrgent ? .orange : tint).frame(width: 25)
        } else if model.showsWeatherActivity {
            Image(systemName: model.weatherSymbol).font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint).frame(width: 25)
        } else {
            Image(systemName: model.awakeUntil != nil ? "cup.and.saucer.fill" : "waveform")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(tint).frame(width: 25)
        }
    }

    @ViewBuilder var trailing: some View {
        if model.calendarUrgent {
            Text(model.calendarBadge).font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText()).foregroundStyle(.orange).frame(width: 25)
        } else if model.session.hasActivity {
            HStack(spacing: 3) {
                Image(systemName: model.session.running ? "timer" : "pause.fill").font(.system(size: 8))
                Text(model.clock).font(.system(size: 9, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
            }.foregroundStyle(tint)
        } else if model.playing {
            PlaybackVisualizer(style: "Bars", playing: model.playing, visible: true,
                               reduceMotion: prefs.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                               color: musicTint, spectrum: model.spectrum).frame(width: 25, height: 20)
        } else if model.showsCalendarActivity {
            Text(model.calendarBadge).font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText()).foregroundStyle(tint).frame(width: 25)
        } else if model.showsWeatherActivity {
            Text(model.weatherTemperatureText).font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7).frame(width: 25)
        } else if model.showsDownloadsActivity {
            HStack(spacing: 3) {
                Image(systemName: "arrow.down").font(.system(size: 8, weight: .semibold))
                Text(model.leadDownload.flatMap {
                    DownloadRules.percentText(bytes: $0.bytes, total: $0.total)
                } ?? "…").font(.system(size: 9, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
            }.foregroundStyle(tint).frame(width: 25)
        } else if model.showsMixerActivity {
            Image(systemName: "slider.vertical.3").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint).frame(width: 25)
        } else {
            Image(systemName: model.charging ? "bolt.fill" : (prefs.theme.motif == .catEars ? "pawprint.fill" : "circle.fill"))
                .font(.system(size: prefs.theme.motif == .catEars && !model.charging ? 9 : 8))
                .foregroundStyle(tint).frame(width: 25)
        }
    }
}

/// The island on a display that is not the active one: the same pill and the same wings, with one
/// job — hand the panel over to this screen. It never expands in place, so there is exactly one live
/// panel and no second copy of the model to keep in step.
struct MirrorIslandView: View {
    @ObservedObject var model: IslandState
    @ObservedObject var prefs: Preferences
    let placement: IslandPlacement
    /// Hovering another display's island shows the preview, exactly as hovering the real one does;
    /// only a click opens the panel. Hover used to expand, which made a pointer crossing the top
    /// edge of a second monitor throw a full panel open there.
    let onPreview: () -> Void
    let onOpen: () -> Void
    @State private var hoverWork: DispatchWorkItem?

    private var tint: Color { prefs.color }
    private var musicTint: Color { (prefs.artworkAdaptiveTint ? model.artworkTint : nil) ?? tint }

    var body: some View {
        let size = CompactBounce.size(restingWidth: pillWidth, topInset: placement.topInset, bounced: false)
        ZStack {
            UnevenRoundedRectangle(bottomLeadingRadius: 15, bottomTrailingRadius: 15)
                .fill(Color.black)
            if placement.hasNotch && model.showsCompactActivity {
                HStack(spacing: 0) {
                    CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .leading)
                        .frame(width: wing, height: size.height)
                    Color.clear.frame(width: placement.notchWidth)
                    CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .trailing)
                        .frame(width: wing, height: size.height)
                }
            } else {
                HStack {
                    CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .leading)
                        .frame(width: 32, height: size.height)
                    Spacer(minLength: 0)
                    CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .trailing)
                        .frame(minWidth: 36).frame(height: size.height)
                }.padding(.horizontal, 10)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onHover { inside in
            hoverWork?.cancel(); hoverWork = nil
            guard inside else { return }
            // The same dwell the active island uses, so a pointer crossing the top edge on its way
            // to somewhere else does not move the panel, and the preview it hands over to is the
            // same one a hover on the real island produces.
            let work = DispatchWorkItem(block: onPreview)
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
        }
        .onTapGesture(perform: onOpen)
        .help("Island on \(placement.displayName)")
        .accessibilityLabel("Island on \(placement.displayName)")
        .accessibilityAddTraits(.isButton)
    }

    /// The width the active island would have on this display: the notch plus its two wings, or
    /// the 192pt pill when there is no notch to hang them from.
    private var pillWidth: CGFloat {
        guard placement.hasNotch else { return placement.compactWidth }
        return placement.notchWidth + (model.showsCompactActivity ? model.wingWidth * 2 : 0)
    }

    private var wing: CGFloat {
        max(25, (pillWidth - placement.notchWidth) / 2)
    }
}

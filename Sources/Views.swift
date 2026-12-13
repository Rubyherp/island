import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Reads the file URLs behind a set of drop providers, in the order the providers were handed over.
///
/// `loadObject` finishes on whichever queue it likes, so appending results as they arrive makes a
/// five-file drop a five-way race. The shelf puts what arrives on top, which turned that race into a
/// visible one: the rows came back in completion order, not in the order of the Finder rows the
/// person had just selected. Each result is slotted back by index instead.
func islandDroppedURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
    guard !providers.isEmpty else { return completion([]) }
    let lock = NSLock()
    var slots = [URL?](repeating: nil, count: providers.count)
    var remaining = providers.count
    for (index, provider) in providers.enumerated() {
        _ = provider.loadObject(ofClass: URL.self) { object, _ in
            let url = (object as? URL).map(ShelfRules.canonicalFileURL)
            lock.lock()
            slots[index] = url
            remaining -= 1
            let complete = remaining == 0
            lock.unlock()
            guard complete else { return }
            DispatchQueue.main.async { completion(slots.compactMap { $0 }) }
        }
    }
}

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
    private var isSoloed: Bool { mixer.soloedAppID == app.id }

    var body: some View {
        HStack(spacing: 7) {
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
                    .foregroundStyle(isMuted ? .gray : (adjusted || isSoloed ? .white.opacity(0.92) : .white.opacity(0.7)))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(width: 74, alignment: .leading)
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
                tint: isSoloed ? tint : (adjusted ? tint : .white.opacity(0.92))
            ) { editing in
                dragging = editing
            }
            .frame(height: 16)

            Text("\(Int(percent.rounded()))%")
                .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(adjusted || isSoloed ? tint : .gray)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .frame(width: 28, alignment: .trailing)

            Button {
                mixer.toggleMute(for: app.id)
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isMuted ? .orange : .gray)
                    .frame(width: 15, height: 15)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isMuted ? "Unmute \(app.name)" : "Mute \(app.name)")
            .accessibilityLabel(isMuted ? "Unmute \(app.name)" : "Mute \(app.name)")

            Button {
                mixer.toggleSolo(for: app.id)
            } label: {
                Image(systemName: "headphones")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(isSoloed ? .black : .gray)
                    .frame(width: 16, height: 16)
                    .background(isSoloed ? tint : Color.white.opacity(0.05), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(isSoloed ? "Unsolo \(app.name)" : "Solo \(app.name) (mute other apps)")
            .accessibilityLabel(isSoloed ? "Unsolo \(app.name)" : "Solo \(app.name)")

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
            // One drop is one batch, in the order of the rows that were dragged, so the shelf lists
            // the whole drop together at the top instead of stacking it in completion order.
            islandDroppedURLs(providers) { urls in
                if !urls.isEmpty { model.addFiles(urls) }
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
            if model.showsCompactActivity {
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
        let menuOpen = (model.showingAwakeMenu || model.showingOutputMenu || model.showingTelemetryMenu) && !model.showingSections
        return VStack(spacing: 8) {
            header
            if model.showingSections {
                SectionsGallery(model: model, tint: tint)
                    .frame(height: 196)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                Group {
                    if model.showsTabStrip {
                        tabStrip.frame(height: 40)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    bodyContent
                        .id(model.tab)
                        .frame(height: model.showsTabStrip ? 110 : 158)
                        .clipped()
                        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                }
                .opacity(model.showingTelemetryMenu ? 0.12 : 1)
                .allowsHitTesting(!menuOpen)
                controlStrip
                    .frame(height: 24)
                    .opacity(model.showingTelemetryMenu ? 0.25 : 1)
                    .allowsHitTesting(!model.showingTelemetryMenu)
            }
        }
        .overlay(alignment: model.showingTelemetryMenu ? .topTrailing : .bottomTrailing) {
            if menuOpen {
                ZStack(alignment: model.showingTelemetryMenu ? .topTrailing : .bottomTrailing) {
                    Color.white.opacity(0.001)
                        .padding(.top, model.showingTelemetryMenu ? 24 : 0)
                        .padding(.bottom, model.showingTelemetryMenu ? 0 : 28)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                                model.showingAwakeMenu = false
                                model.showingOutputMenu = false
                                model.showingTelemetryMenu = false
                            }
                        }
                    if model.showingTelemetryMenu {
                        SystemTelemetryDropdown(model: model, tint: tint)
                            .padding(.top, 26)
                    } else if model.showingAwakeMenu {
                        KeepAwakeDropdown(model: model, tint: tint)
                            .padding(.bottom, 30)
                    } else if model.showingOutputMenu {
                        AudioOutputDropdown(outputs: model.audioOutputs, model: model, tint: tint)
                            .padding(.bottom, 30)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: model.showingTelemetryMenu ? .topTrailing : .bottomTrailing)))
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
            Button {
                model.feedback(.control)
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    model.showingAwakeMenu = false
                    model.showingOutputMenu = false
                    model.showingTelemetryMenu.toggle()
                }
            } label: {
                let anyBadgeShown = prefs.showCPU || prefs.showGPU || prefs.showRAM
                    || (prefs.showTemp && model.cpuTempC > 0)
                    || prefs.showNetwork
                    || (prefs.showFanSpeed && model.hasFans)
                    || (prefs.showBluetoothBattery && !model.peripheralBatteries.isEmpty)
                    || (prefs.showBattery && model.hasBattery)
                HStack(spacing: 5) {
                    if !anyBadgeShown {
                        Image(systemName: "cpu")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(model.showingTelemetryMenu ? tint : .gray)
                    }
                    if prefs.showCPU {
                        Text("\(model.cpuPercent)% CPU")
                            .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(model.showingTelemetryMenu ? tint : .gray)
                    }
                    if prefs.showTemp && model.cpuTempC > 0 {
                        Text("\(model.cpuTempC)°C")
                            .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(model.cpuTempC >= 85 ? .orange : (model.showingTelemetryMenu ? tint : .gray))
                    }
                    if prefs.showGPU {
                        Text("\(model.gpuPercent)% GPU")
                            .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(model.showingTelemetryMenu ? tint : .gray)
                    }
                    if prefs.showRAM {
                        Text("\(model.memoryPercent)% RAM")
                            .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(model.showingTelemetryMenu ? tint : .gray)
                    }
                    if prefs.showNetwork {
                        Text("↓\(model.netDownText)")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(model.showingTelemetryMenu ? tint : .gray)
                    }
                    if prefs.showFanSpeed && model.hasFans {
                        HStack(spacing: 2) {
                            Image(systemName: "fanblades.fill").font(.system(size: 8.5))
                            Text("\(model.fanRPM)")
                                .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(model.showingTelemetryMenu ? tint : .gray)
                    }
                    if prefs.showBluetoothBattery {
                        ForEach(model.peripheralBatteries.prefix(2)) { dev in
                            HStack(spacing: 2) {
                                Image(systemName: dev.symbol).font(.system(size: 9))
                                if let b = dev.battery {
                                    Text(b).font(.system(size: 9)).monospacedDigit()
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(dev.isConnected ? tint : .gray)
                        }
                    }
                    if prefs.showBattery && model.hasBattery {
                        Label("\(model.battery)%", systemImage: model.charging ? "battery.100percent.bolt" : "battery.75percent")
                            .font(.system(size: 10)).foregroundStyle(.gray)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(model.showingTelemetryMenu ? tint.opacity(0.15) : Color.white.opacity(0.04), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Click for CPU, GPU, RAM, Fan & Battery details")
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
        case 11: systemView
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
                HStack(spacing: 5) {
                    Button { model.toggleTimer() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: model.session.running ? "pause.fill" : "play.fill")
                            Text(model.session.running ? "Pause" : "Start")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                            .font(.system(size: 11, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(prefs.theme.gradient, in: Capsule()).foregroundStyle(.black)
                    }.buttonStyle(.plain)
                    if model.session.remaining == 0 && !model.session.isBreak {
                        Button { model.startBreak(5) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "cup.and.saucer.fill")
                                Text("5m Break")
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                                .font(.system(size: 9.5, weight: .semibold))
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8).padding(.vertical, 7)
                                .background(tint.opacity(0.16), in: Capsule())
                                .foregroundStyle(tint)
                        }
                        .buttonStyle(.plain)
                        .help("Start a 5-minute break")
                    } else {
                        HStack(spacing: 3) {
                            Button { model.adjustTimerMinutes(by: -5) } label: {
                                Text("-5m")
                                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(model.session.remaining > 5 * 60 ? 0.8 : 0.35))
                                    .padding(.horizontal, 6)
                                    .frame(height: 22)
                                    .background(Color.white.opacity(0.06), in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(model.session.remaining <= 60)
                            .help("Subtract 5 minutes")

                            Button { model.adjustTimerMinutes(by: 5) } label: {
                                Text("+5m")
                                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(tint)
                                    .padding(.horizontal, 6)
                                    .frame(height: 22)
                                    .background(tint.opacity(0.13), in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Add 5 minutes")
                        }
                    }
                    iconButton("arrow.counterclockwise", title: "Reset timer") { model.resetTimer() }
                }
                HStack(spacing: 4.5) {
                    if model.focusDailyStats.sessions > 0 {
                        HStack(spacing: 2.5) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 7.5, weight: .semibold))
                                .foregroundStyle(tint)
                            Text("\(model.focusDailyStats.sessions) today (\(model.focusDailyStats.minutes)m)")
                                .font(.system(size: 8, weight: .medium))
                                .foregroundStyle(.white.opacity(0.82))
                                .fixedSize()
                        }
                        .help("\(model.completed) total sessions completed all-time")
                    } else {
                        Text("\(model.completed) done")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.gray)
                            .fixedSize()
                    }
                    Text("·")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.gray.opacity(0.5))
                    Image(systemName: model.focusAudio.isPlaying ? "waveform" : "speaker.slash")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(model.focusAudio.isPlaying ? tint : .gray)
                    HStack(spacing: 2.5) {
                        ForEach(FocusSoundscapeMode.allCases) { mode in
                            Button {
                                model.focusAudio.select(mode)
                                model.feedback(.control)
                            } label: {
                                Text(mode.shortLabel)
                                    .font(.system(size: 7.5, weight: model.focusAudio.mode == mode ? .bold : .medium))
                                    .foregroundStyle(model.focusAudio.mode == mode ? .black : .gray)
                                    .fixedSize()
                                    .padding(.horizontal, 4.5)
                                    .frame(height: 15)
                                    .background(model.focusAudio.mode == mode ? tint : Color.white.opacity(0.05), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(mode.helpText)
                        }
                    }
                }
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
                Group {
                    switch model.mediaSubmode {
                    case .standard:
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Button { model.openPlayer() } label: { Text(model.track).font(.system(size: 13, weight: .semibold)).lineLimit(1) }
                                    .buttonStyle(.plain).help("Open \(model.playerDisplayName) · Right-click to copy track info")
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
                        }
                        .contextMenu {
                            if !model.player.isEmpty && !model.track.isEmpty && model.track != "Ready when you are" && model.track != "Not Playing" {
                                Button("Copy “\(model.artist.isEmpty ? model.track : "\(model.track) — \(model.artist)")”") {
                                    model.copyNowPlayingTrack()
                                }
                                Divider()
                            }
                            Button("Open \(model.playerDisplayName)") { model.openPlayer() }
                            if !model.player.isEmpty {
                                Button("Show Synchronized Lyrics") { model.toggleMediaSubmode(.lyrics) }
                                Button("Show Up Next Queue") { model.toggleMediaSubmode(.queue) }
                            }
                        }
                    case .queue:
                        QueueView(model: model, tint: musicTint)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
                    case .lyrics:
                        LyricsView(model: model, tint: musicTint)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
                    }
                }
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.mediaSubmode)
                .frame(maxWidth: .infinity, alignment: .leading)

                if prefs.visualizerStyle != "Off" {
                    PlaybackVisualizer(style: prefs.visualizerStyle, playing: model.playing,
                        visible: model.presentation == .full && model.contentVisible && model.tab == 1,
                        reduceMotion: prefs.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                        color: musicTint, spectrum: model.spectrum).frame(width: 44, height: 44)
                }
            }.frame(height: 70)
            MusicTimeline(model: model).frame(height: 19)
            HStack(spacing: 6) {
                Text(model.album).lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Button {
                        model.toggleMediaSubmode(.queue)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 8, weight: model.mediaSubmode == .queue ? .bold : .medium))
                            Text("Queue")
                                .font(.system(size: 8.5, weight: model.mediaSubmode == .queue ? .semibold : .medium))
                        }
                        .foregroundStyle(model.mediaSubmode == .queue ? tint : .gray)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(model.mediaSubmode == .queue ? tint.opacity(0.18) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help(model.mediaSubmode == .queue ? "Close queue" : "Up Next queue")
                    .accessibilityLabel("Up Next queue")

                    Button {
                        model.toggleMediaSubmode(.lyrics)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "quote.bubble")
                                .font(.system(size: 8, weight: model.mediaSubmode == .lyrics ? .bold : .medium))
                            Text("Lyrics")
                                .font(.system(size: 8.5, weight: model.mediaSubmode == .lyrics ? .semibold : .medium))
                        }
                        .foregroundStyle(model.mediaSubmode == .lyrics ? tint : .gray)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(model.mediaSubmode == .lyrics ? tint.opacity(0.18) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help(model.mediaSubmode == .lyrics ? "Close lyrics" : "Synchronized lyrics")
                    .accessibilityLabel("Lyrics")
                }
                .disabled(model.player.isEmpty)

                Button {
                    model.audioOutputs.refresh()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        model.showingAwakeMenu = false
                        model.showingTelemetryMenu = false
                        model.showingOutputMenu.toggle()
                    }
                    model.feedback(.control)
                } label: {
                    let currentOut = model.audioOutputs.selected
                    HStack(spacing: 3) {
                        Image(systemName: currentOut?.symbol ?? "airplay.audio")
                            .font(.system(size: 8, weight: .medium))
                        Text(currentOut?.name ?? "Output")
                            .font(.system(size: 8.5, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: 74, alignment: .leading)
                    }
                    .foregroundStyle(model.showingOutputMenu ? tint : .gray)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(model.showingOutputMenu ? tint.opacity(0.18) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("Switch audio output (\(model.audioOutputs.selected?.name ?? "Output"))")
                .accessibilityLabel("Switch audio output")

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
                                    if ImageActions.isImage(url) {
                                        iconButton("text.viewfinder", title: "Copy text from image (OCR)") {
                                            let target = model.resolveShelfFile(url) ?? url
                                            ImageActions.extractTextToClipboard(from: target, onText: { text in
                                                if model.clipboard.recording { model.clipboard.record(text) }
                                            }) { msg in
                                                model.setShelfNotice(msg)
                                                model.showGestureHint(msg)
                                            }
                                        }
                                    }
                                    iconButton("doc.on.doc", title: "Copy \(url.lastPathComponent) to clipboard") {
                                        model.copySingleFileToPasteboard(url)
                                    }
                                    iconButton("eye", title: "Quick Look \(url.lastPathComponent) (Space)") {
                                        model.previewFile(url)
                                    }
                                    iconButton("arrow.up.forward.square", title: "Open \(url.lastPathComponent)") { model.openFile(url) }
                                    iconButton("magnifyingglass", title: "Reveal \(url.lastPathComponent) in Finder") {
                                        if let target = model.resolveShelfFile(url) {
                                            NSWorkspace.shared.activateFileViewerSelecting([target])
                                        } else {
                                            model.setShelfNotice("File no longer on disk")
                                        }
                                    }
                                    iconButton("xmark", title: "Remove \(url.lastPathComponent)") { model.removeFile(url) }
                                }.padding(4).background(model.shelfSelection.contains(url) ? tint.opacity(0.13) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                .contextMenu {
                                    Button("Quick Look") { model.previewFile(url) }
                                    Button("Open") { model.openFile(url) }
                                    Button("Reveal in Finder") {
                                        if let target = model.resolveShelfFile(url) {
                                            NSWorkspace.shared.activateFileViewerSelecting([target])
                                        } else {
                                            model.setShelfNotice("File no longer on disk")
                                        }
                                    }
                                    Divider()
                                    Button("Copy File") { model.copySingleFileToPasteboard(url) }
                                    Button("Copy File Path") { model.copySingleFilePath(url) }
                                    if ImageActions.isImage(url) {
                                        Button("Copy Text from Image (OCR)") {
                                            let target = model.resolveShelfFile(url) ?? url
                                            ImageActions.extractTextToClipboard(from: target, onText: { text in
                                                if model.clipboard.recording { model.clipboard.record(text) }
                                            }) { msg in
                                                model.setShelfNotice(msg)
                                                model.showGestureHint(msg)
                                            }
                                        }
                                    }
                                    Button("Share via AirDrop…") {
                                        if let target = model.resolveShelfFile(url) {
                                            model.airDropFiles([target])
                                        }
                                    }
                                    Divider()
                                    Button("Remove from Shelf") { model.removeFile(url) }
                                }
                                .onDrag {
                                    let target = model.resolveShelfFile(url) ?? url
                                    return NSItemProvider(contentsOf: target) ?? NSItemProvider()
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .contentShape(Rectangle())
                    HStack(spacing: 5.5) {
                        Text(model.notice.isEmpty ? model.shelfSummaryText : model.notice)
                            .font(.system(size: 9, weight: model.notice.isEmpty ? .regular : .medium))
                            .foregroundStyle(model.notice.isEmpty ? .gray : tint)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                            .animation(.easeInOut(duration: 0.18), value: model.notice)
                        Spacer(minLength: 4)
                        Button("Preview") { model.previewSelection() }.disabled(model.files.isEmpty).help("Space to preview selected files")
                        Button("Copy") { model.copySelectionToPasteboard() }.disabled(model.files.isEmpty).help("Copy files to clipboard (⌘C)")
                        Button("Path") { model.copySelectionPaths() }.disabled(model.files.isEmpty).help("Copy POSIX file path(s) to clipboard")
                        if model.canMergeSelectionToPDF {
                            Button("PDF") { model.mergeSelectionToPDF() }.foregroundStyle(tint).help("Combine selected images and PDFs into a single PDF")
                        }
                        Button("Zip") { model.archiveSelection() }.disabled(model.files.isEmpty).help("Create a .zip archive in Finder")
                        ShelfAirDropButton(model: model).frame(width: 66, height: 22)
                        Button("Remove") { model.removeSelection() }.disabled(model.shelfSelection.isEmpty)
                        Button("Add") { model.chooseFiles() }.foregroundStyle(tint)
                    }.buttonStyle(.plain).font(.system(size: 9.5, weight: .medium))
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
            // The received items are listed in the order they were dragged, not the order the
            // provider loads happened to finish in.
            islandDroppedURLs(providers) { urls in
                if !urls.isEmpty { model.airDropFiles(urls) }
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
                        onAddEvent: { model.addCalendarEvent($0) },
                        onStartFocus: { model.startFocusOnEvent($0) },
                        onCopyText: { text, hint in model.copyTextToPasteboard(text, hint: hint) })
    }
    var weatherView: some View {
        WeatherTabView(snapshot: model.weather,
                       status: model.weatherStatus,
                       unit: WeatherUnit(rawValue: prefs.weatherUnit) ?? .celsius,
                       tint: tint,
                       currentCity: prefs.weatherCity,
                       savedCities: prefs.savedWeatherCities,
                       searchResults: model.weatherResults,
                       searching: model.weatherSearching,
                       searchError: model.weatherError,
                       onSettings: { model.settingsSection = "Weather"; model.onSettings?() },
                       onRefresh: { model.refreshWeather(force: true) },
                       onToggleUnit: { model.toggleWeatherUnit() },
                       onSelectCity: { model.selectWeatherCity($0) },
                       onRemoveCity: { model.removeSavedWeatherCity($0) },
                       onSearchCity: { query in
                           model.weatherQuery = query
                           model.searchWeather()
                       },
                       onFocusInput: { model.onTextInputFocus?() })
    }
    var mixerView: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text("MIXER")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(.gray)
                if !model.mixer.apps.isEmpty {
                    Text("\(model.mixer.apps.count) ACTIVE")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(tint)
                }
                if model.mixer.hasLevels || model.mixer.soloedAppID != nil {
                    Button {
                        model.mixer.resetAll()
                        model.feedback(.control)
                        model.showGestureHint("All apps reset to 100%")
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 7.5, weight: .semibold))
                            Text("Reset")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .foregroundStyle(tint)
                        .padding(.horizontal, 5.5)
                        .frame(height: 15)
                        .background(tint.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Restore all apps to 100% and clear solo/mute")
                }
                Spacer(minLength: 4)
                Button {
                    model.audioOutputs.refresh()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        model.showingAwakeMenu = false
                        model.showingTelemetryMenu = false
                        model.showingOutputMenu.toggle()
                    }
                    model.feedback(.control)
                } label: {
                    let currentOut = model.audioOutputs.selected
                    HStack(spacing: 4) {
                        Image(systemName: currentOut?.symbol ?? "airplay.audio")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(model.showingOutputMenu ? .black : tint)
                        Text(currentOut?.name ?? "Sound Output")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(model.showingOutputMenu ? .black : .white.opacity(0.9))
                            .lineLimit(1)
                            .frame(maxWidth: 130, alignment: .leading)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(model.showingOutputMenu ? .black.opacity(0.75) : .gray)
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 17)
                    .background(model.showingOutputMenu ? tint : Color.white.opacity(0.06), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Switch system sound output (\(model.audioOutputs.selected?.name ?? "Choose device"))")
                .accessibilityLabel("Switch sound output")
            }
            .frame(height: 17)

            if model.mixer.apps.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "speaker.slash").font(.system(size: 16)).foregroundStyle(.gray)
                    Text(model.mixer.status.isEmpty ? "No app is playing sound" : model.mixer.status)
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                    Text("Play something, then pull a row below 100%.")
                        .font(.system(size: 8.5)).foregroundStyle(.gray)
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
                                    onCopyFile: { model.copySingleFileToPasteboard(finished.url) },
                                    onCopyPath: { model.copySingleFilePath(finished.url) },
                                    onExtract: DownloadRules.isArchive(finished.url) ? { model.extractArchive(finished.url) } : nil,
                                    onOCR: ImageActions.isImage(finished.url) ? {
                                        ImageActions.extractTextToClipboard(from: finished.url, onText: { text in
                                            if model.clipboard.recording { model.clipboard.record(text) }
                                        }) { msg in
                                            model.feedback(.control)
                                            model.showGestureHint(msg)
                                        }
                                    } : nil,
                                    onAirDrop: { model.airDropFiles([finished.url]) },
                                    onAddToShelf: { model.addFiles([finished.url]) },
                                    onReveal: { NSWorkspace.shared.activateFileViewerSelecting([finished.url]) },
                                    onTrash: { model.trashCompletedDownload(finished) },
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
        ScreenHubView(model: model, tint: tint)
    }
    var systemView: some View {
        SystemTabView(model: model, tint: tint)
    }
    var clipboardView: some View {
        ClipboardTabView(store: model.clipboard,
                         recording: model.prefs.clipboardHistory,
                         tint: tint,
                         onToggle: { model.toggleClipboardHistory() },
                         onSelect: { model.selectClipboardEntry($0) },
                         onPreview: { model.onPreviewImage?($0) },
                         onOCR: { url in
                             ImageActions.extractTextToClipboard(from: url, onText: { text in
                                 if model.clipboard.recording { model.clipboard.record(text) }
                             }) { msg in
                                 model.feedback(.control)
                                 model.showGestureHint(msg)
                             }
                         },
                         onSaveToShelf: { entry in
                             if let fileURL = model.clipboard.exportToFile(entry) {
                                 model.addFiles([fileURL])
                                 model.feedback(.control)
                                 model.showGestureHint("Saved \(fileURL.lastPathComponent) to Shelf")
                             }
                         },
                         onClean: { entry in
                             if let label = model.clipboard.cleanAndCopy(entry) {
                                 model.feedback(.control)
                                 model.showGestureHint(label)
                             }
                         },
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
                         activeFocusTaskID: model.activeFocusReminder?.id,
                         onStartFocus: { model.startFocusOnReminder($0) },
                         onFocusInput: { model.onTextInputFocus?() },
                         focusRevision: model.searchFocusRevision)
    }
}

struct SparklineShape: Shape {
    let points: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count >= 2 else { return path }
        let stepX = rect.width / CGFloat(points.count - 1)
        for (idx, val) in points.enumerated() {
            let clamped = min(1.0, max(0.0, val))
            let x = CGFloat(idx) * stepX
            let y = rect.height - CGFloat(clamped) * (rect.height - 2) - 1
            if idx == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

/// Full-width System & Batteries tab (`IslandTab.system`).
/// Left side shows a 3×2 grid of hardware telemetry (CPU, GPU, RAM, Fans, Network, Thermal) with live sparklines;
/// right side shows Mac battery and connected/nearby Bluetooth accessories (AirPods L/R/Case).
/// Clicking any metric toggles whether it is pinned inline in the header and hover preview bar.
struct SystemTabView: View {
    @ObservedObject var model: IslandState
    let tint: Color

    enum DetailCategory: String, Identifiable {
        case cpu = "CPU"
        case gpu = "GPU"
        case ram = "RAM"
        case disk = "Disk"
        case fans = "Fans"
        case net = "Net"
        case temp = "Temp"
        case battery = "Batt"
        var id: String { rawValue }
    }

    @State private var selectedCategory: DetailCategory? = nil

    private let gridColumns = [
        GridItem(.flexible(minimum: 74), spacing: 5),
        GridItem(.flexible(minimum: 74), spacing: 5),
        GridItem(.flexible(minimum: 74), spacing: 5)
    ]

    var body: some View {
        Group {
            if let category = selectedCategory {
                detailInspector(for: category)
            } else {
                overviewGrid
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
    }

    private var overviewGrid: some View {
        HStack(alignment: .top, spacing: 7) {
            // Left: 3x2 Hardware Telemetry Grid (2 rows x 50pt + 5pt spacing = 105pt)
            LazyVGrid(columns: gridColumns, spacing: 5) {
                hardwareTile(
                    icon: "cpu.fill",
                    title: "CPU",
                    value: "\(model.cpuPercent)%",
                    subtitle: model.cpuTempC > 0 ? "\(model.cpuTempC)°C · Load" : "Processor",
                    fraction: Double(model.cpuPercent) / 100.0,
                    sparkline: model.cpuHistory,
                    color: model.cpuPercent > 80 ? .orange : tint,
                    pinned: model.prefs.showCPU,
                    onInspect: { selectedCategory = .cpu },
                    onTogglePin: { model.prefs.showCPU.toggle() }
                )

                hardwareTile(
                    icon: "display",
                    title: "GPU",
                    value: "\(model.gpuPercent)%",
                    subtitle: model.gpuMemorySummary.isEmpty
                        ? (model.gpuTempC > 0 ? "\(model.gpuTempC)°C" : "Graphics")
                        : model.gpuMemorySummary,
                    fraction: Double(model.gpuPercent) / 100.0,
                    sparkline: model.gpuHistory,
                    color: model.gpuPercent > 80 ? .orange : tint,
                    pinned: model.prefs.showGPU,
                    onInspect: { selectedCategory = .gpu },
                    onTogglePin: { model.prefs.showGPU.toggle() }
                )

                hardwareTile(
                    icon: "memorychip",
                    title: "RAM",
                    value: "\(model.memoryPercent)%",
                    subtitle: model.memorySummary.isEmpty ? "Memory" : model.memorySummary,
                    fraction: Double(model.memoryPercent) / 100.0,
                    sparkline: nil,
                    color: model.memoryPercent > 85 ? .orange : tint,
                    pinned: model.prefs.showRAM,
                    onInspect: { selectedCategory = .ram },
                    onTogglePin: { model.prefs.showRAM.toggle() }
                )

                hardwareTile(
                    icon: "fanblades.fill",
                    title: "Fans",
                    value: model.hasFans ? "\(model.fanRPM)" : "Passive",
                    subtitle: model.hasFans ? (model.fanSummary.isEmpty ? "RPM" : model.fanSummary) : "Silent",
                    fraction: model.hasFans ? Double(model.fanPercent) / 100.0 : 0,
                    sparkline: nil,
                    color: model.fanPercent > 80 ? .orange : tint,
                    pinned: model.prefs.showFanSpeed,
                    onInspect: { selectedCategory = .fans },
                    onTogglePin: { model.prefs.showFanSpeed.toggle() }
                )

                hardwareTile(
                    icon: "arrow.up.arrow.down",
                    title: "Net",
                    value: model.netDownText,
                    subtitle: "↑ \(model.netUpText)",
                    fraction: model.netHistory.last ?? 0,
                    sparkline: model.netHistory,
                    color: tint,
                    pinned: model.prefs.showNetwork,
                    onInspect: { selectedCategory = .net },
                    onTogglePin: { model.prefs.showNetwork.toggle() }
                )

                hardwareTile(
                    icon: "thermometer.medium",
                    title: "Temp",
                    value: model.cpuTempC > 0 ? "\(model.cpuTempC)°C" : "--",
                    subtitle: model.gpuTempC > 0 ? "GPU \(model.gpuTempC)°C" : "SoC Die",
                    fraction: model.cpuTempC > 0 ? Double(min(100, max(0, model.cpuTempC - 25))) / 75.0 : 0,
                    sparkline: model.telemetry.tempHistory,
                    color: model.cpuTempC >= 85 ? .orange : tint,
                    pinned: model.prefs.showTemp,
                    onInspect: { selectedCategory = .temp },
                    onTogglePin: { model.prefs.showTemp.toggle() }
                )
            }
            .frame(maxWidth: .infinity)

            // Right: Mac Battery & Bluetooth Peripherals (15pt header + 4pt + 41pt Mac + 4pt + 41pt BT = 105pt)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text("BATTERIES")
                        .font(.system(size: 8, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.gray)
                    Spacer(minLength: 2)
                    Button {
                        model.telemetry.refreshCPU()
                        model.syncTelemetryFields()
                        model.bluetooth.refresh()
                        model.refreshBattery()
                        model.feedback(.control)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.gray)
                    }
                    .buttonStyle(.plain)
                    .help("Refresh telemetry and batteries")
                    Button {
                        model.settingsSection = "Appearance"
                        model.onSettings?()
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.gray)
                    }
                    .buttonStyle(.plain)
                    .help("Configure Hardware & Batteries in Settings")
                }
                .padding(.horizontal, 2)
                .frame(height: 15)

                if model.hasBattery {
                    hardwareTile(
                        icon: model.charging ? "battery.100percent.bolt" : "battery.75percent",
                        title: "Mac",
                        value: "\(model.battery)%",
                        subtitle: model.charging ? "Charging" : "On battery",
                        fraction: Double(model.battery) / 100.0,
                        sparkline: nil,
                        color: model.battery <= 20 && !model.charging ? .orange : .green,
                        pinned: model.prefs.showBattery,
                        height: 41,
                        onInspect: { selectedCategory = .battery },
                        onTogglePin: { model.prefs.showBattery.toggle() }
                    )
                }

                if let firstBT = model.peripheralBatteries.first {
                    bluetoothRow(firstBT)
                        .frame(height: 41)
                } else {
                    Button {
                        selectedCategory = .battery
                        model.feedback(.control)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "airpodspro")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.gray)
                            Text("No BT battery")
                                .font(.system(size: 8))
                                .foregroundStyle(.gray)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 41, alignment: .leading)
                        .padding(.horizontal, 7)
                        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 132, height: 105, alignment: .top)
        }
        .frame(height: 105, alignment: .top)
    }

    @ViewBuilder
    private func detailInspector(for category: DetailCategory) -> some View {
        let t = model.telemetry
        // Strictly fixed 105pt layout: 20pt top bar + 4pt + 28pt chart + 4pt + 49pt cards = 105pt
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Button {
                    selectedCategory = nil
                    model.feedback(.control)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 8, weight: .bold))
                        Text("Back")
                            .font(.system(size: 8.5, weight: .semibold))
                            .fixedSize()
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .frame(height: 19)
                    .background(tint.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Text(detailTitle(for: category))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 2)

                HStack(spacing: 2) {
                    ForEach([DetailCategory.cpu, .gpu, .ram, .disk, .fans, .net, .temp, .battery]) { cat in
                        Button {
                            selectedCategory = cat
                            model.feedback(.control)
                        } label: {
                            Text(cat.rawValue)
                                .font(.system(size: 7.5, weight: selectedCategory == cat ? .bold : .medium))
                                .foregroundStyle(selectedCategory == cat ? .black : .gray)
                                .fixedSize()
                                .padding(.horizontal, 4)
                                .frame(height: 17)
                                .background(selectedCategory == cat ? tint : Color.white.opacity(0.05), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    togglePin(for: category)
                    model.feedback(.control)
                } label: {
                    let pinned = isPinned(category)
                    HStack(spacing: 3) {
                        Image(systemName: pinned ? "eye.fill" : "eye.slash")
                            .font(.system(size: 7.5))
                        Text(pinned ? "Shown" : "Hidden")
                            .font(.system(size: 7.5, weight: .semibold))
                            .fixedSize()
                    }
                    .foregroundStyle(pinned ? tint : .gray)
                    .padding(.horizontal, 6)
                    .frame(height: 19)
                    .background(Color.white.opacity(pinned ? 0.08 : 0.04), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(height: 20)

            // Middle: Full-width Sparkline or Segmented Bar (exact 28pt height)
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.white.opacity(0.04))
                if let points = detailSparkline(for: category), points.count >= 2 {
                    SparklineShape(points: points)
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                } else if category == .ram && t.memoryTotalGB > 0 {
                    GeometryReader { geo in
                        let w = max(1, geo.size.width - 12)
                        let total = max(1, t.memoryTotalGB)
                        let appW = w * CGFloat(min(1, t.memoryAppGB / total))
                        let wiredW = w * CGFloat(min(1, t.memoryWiredGB / total))
                        let compW = w * CGFloat(min(1, t.memoryCompressedGB / total))
                        HStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 3.5).fill(tint).frame(width: max(4, appW))
                            RoundedRectangle(cornerRadius: 3.5).fill(Color.orange).frame(width: max(4, wiredW))
                            RoundedRectangle(cornerRadius: 3.5).fill(Color.purple).frame(width: max(3, compW))
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                    }
                } else {
                    GeometryReader { geo in
                        let frac = detailFraction(for: category)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 7)
                            Capsule().fill(tint).frame(width: max(6, (geo.size.width - 16) * frac), height: 7)
                        }
                        .padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                    }
                }
            }
            .frame(height: 28)

            // Bottom: 4-card breakdown grid (exact 49pt height on every card)
            let cards = detailCards(for: category)
            HStack(spacing: 5) {
                ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                    inspectorCardView(card, category: category, allCards: cards)
                }
            }
            .frame(height: 49)
        }
        .frame(height: 105, alignment: .top)
    }

    private struct InspectorCard {
        let label: String
        let value: String
        let sub: String
        var app: AppResourceUsage? = nil
        var copyValue: String? = nil
        var copyLabel: String? = nil
        var helpText: String? = nil
    }

    @ViewBuilder
    private func inspectorCardView(_ card: InspectorCard, category: DetailCategory, allCards: [InspectorCard]) -> some View {
        let isActionable = card.app != nil || card.copyValue != nil
        ZStack(alignment: .topTrailing) {
            Button {
                if let app = card.app {
                    model.activateProcess(app)
                } else if let copyVal = card.copyValue {
                    model.copyDiagnostic(copyVal, label: card.copyLabel ?? "Copied \(card.label)")
                } else {
                    model.copyDiagnostic("\(card.label): \(card.value) (\(card.sub))", label: "Copied \(card.label)")
                }
            } label: {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 3) {
                        Text(card.label)
                            .font(.system(size: 7.5, weight: .medium))
                            .foregroundStyle(.gray)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if card.app != nil {
                            Color.clear.frame(width: 28, height: 10)
                        } else if card.copyValue != nil {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 6.5, weight: .semibold))
                                .foregroundStyle(tint.opacity(0.85))
                        }
                    }
                    Text(card.value)
                        .font(.system(size: 9.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(card.sub)
                        .font(.system(size: 7))
                        .foregroundStyle(.gray.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 49)
                .background(Color.white.opacity(isActionable ? 0.055 : 0.045), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help(card.helpText ?? (card.app != nil ? "Click to activate \(card.label) · Click × to Force Quit" : "Click to copy \(card.label)"))

            if let app = card.app {
                HStack(spacing: 1) {
                    SystemProcessMenuButton(
                        app: app,
                        onActivate: { model.activateProcess(app) },
                        onReveal: { model.revealProcess(app) },
                        onCopy: { model.copyDiagnostic("\(app.name) (\(app.value))", label: "Copied \(app.name)") },
                        onQuit: { model.quitProcess(app, force: false) },
                        onForceQuit: { model.quitProcess(app, force: true) },
                        onActivityMonitor: { model.openActivityMonitor() },
                        hold: { model.interacting = $0 }
                    )
                    .frame(width: 14, height: 16)

                    Button {
                        model.quitProcess(app, force: true)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.orange.opacity(0.85))
                            .frame(width: 15, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Force Quit \(app.name)")
                    .accessibilityLabel("Force Quit \(app.name)")
                }
                .padding(.top, 3)
                .padding(.trailing, 4)
            }
        }
        .frame(height: 49)
        .contextMenu {
            if let app = card.app {
                Button("Force Quit \(app.name)") { model.quitProcess(app, force: true) }
                Button("Quit \(app.name)") { model.quitProcess(app, force: false) }
                Divider()
                Button("Activate \(app.name)") { model.activateProcess(app) }
                Button("Reveal App in Finder") { model.revealProcess(app) }
                Button("Copy “\(app.name) (\(app.value))”") {
                    model.copyDiagnostic("\(app.name) (\(app.value))", label: "Copied \(app.name)")
                }
                Divider()
                Button("Open Activity Monitor") { model.openActivityMonitor() }
            } else {
                Button("Copy \(card.label) (\(card.value))") {
                    let val = card.copyValue ?? "\(card.label): \(card.value)"
                    model.copyDiagnostic(val, label: card.copyLabel ?? "Copied \(card.label)")
                }
                Button("Copy All \(category.rawValue) Diagnostics") {
                    let summary = allCards.map { "\($0.label): \($0.value) (\($0.sub))" }.joined(separator: " · ")
                    model.copyDiagnostic(summary, label: "Copied \(category.rawValue) summary")
                }
                Divider()
                Button("Open Activity Monitor") { model.openActivityMonitor() }
            }
        }
    }

    private func detailTitle(for category: DetailCategory) -> String {
        switch category {
        case .cpu: return "CPU · \(model.cpuPercent)%"
        case .gpu: return "GPU · \(model.gpuPercent)%"
        case .ram: return "Memory · \(model.memoryPercent)%"
        case .disk: return model.telemetry.diskSummary.isEmpty ? "SSD Storage" : "SSD · \(model.telemetry.diskSummary)"
        case .fans: return model.hasFans ? "Cooling · \(model.fanRPM) RPM" : "Cooling · Passive"
        case .net: return "Network · ↓\(model.netDownText)"
        case .temp: return model.cpuTempC > 0 ? "Thermal · \(model.cpuTempC)°C" : "Thermal Sensors"
        case .battery: return "Power · \(model.battery)%"
        }
    }

    private func isPinned(_ category: DetailCategory) -> Bool {
        switch category {
        case .cpu: return model.prefs.showCPU
        case .gpu: return model.prefs.showGPU
        case .ram, .disk: return model.prefs.showRAM
        case .fans: return model.prefs.showFanSpeed
        case .net: return model.prefs.showNetwork
        case .temp: return model.prefs.showTemp
        case .battery: return model.prefs.showBattery
        }
    }

    private func togglePin(for category: DetailCategory) {
        switch category {
        case .cpu: model.prefs.showCPU.toggle()
        case .gpu: model.prefs.showGPU.toggle()
        case .ram, .disk: model.prefs.showRAM.toggle()
        case .fans: model.prefs.showFanSpeed.toggle()
        case .net: model.prefs.showNetwork.toggle()
        case .temp: model.prefs.showTemp.toggle()
        case .battery: model.prefs.showBattery.toggle()
        }
    }

    private func detailSparkline(for category: DetailCategory) -> [Double]? {
        switch category {
        case .cpu: return model.cpuHistory
        case .gpu: return model.gpuHistory
        case .net: return model.netHistory
        case .temp: return model.telemetry.tempHistory
        default: return nil
        }
    }

    private func detailFraction(for category: DetailCategory) -> Double {
        switch category {
        case .cpu: return Double(model.cpuPercent) / 100.0
        case .gpu: return Double(model.gpuPercent) / 100.0
        case .ram: return Double(model.memoryPercent) / 100.0
        case .disk: return Double(model.telemetry.diskPercent) / 100.0
        case .fans: return model.hasFans ? Double(model.fanPercent) / 100.0 : 0.05
        case .net: return model.netHistory.last ?? 0
        case .temp: return model.cpuTempC > 0 ? Double(min(100, max(0, model.cpuTempC - 25))) / 75.0 : 0
        case .battery: return Double(model.battery) / 100.0
        }
    }

    private func detailCards(for category: DetailCategory) -> [InspectorCard] {
        let t = model.telemetry
        switch category {
        case .cpu:
            let c1 = t.topCPUApps.first
            let c2 = t.topCPUApps.dropFirst().first
            let c3 = t.topCPUApps.dropFirst(2).first
            return [
                InspectorCard(label: "User / Sys", value: "\(t.cpuUserPercent)% / \(t.cpuSystemPercent)%", sub: "Idle \(t.cpuIdlePercent)% · \(t.coreCount) cores"),
                InspectorCard(label: c1?.name ?? "Top App 1", value: c1?.value ?? "Idle", sub: c1 != nil ? "Click to focus · × Force Quit" : "Highest CPU", app: c1),
                InspectorCard(label: c2?.name ?? "Top App 2", value: c2?.value ?? "--", sub: c2 != nil ? "Click to focus · × Force Quit" : "2nd highest", app: c2),
                InspectorCard(label: c3?.name ?? "CPU Die Temp", value: c3?.value ?? (model.cpuTempC > 0 ? "\(model.cpuTempC)°C" : "--"), sub: c3 != nil ? "Click to focus · × Force Quit" : "Thermal: \(t.thermalStateText)", app: c3)
            ]
        case .gpu:
            return [
                InspectorCard(label: "Device Load", value: "\(model.gpuPercent)%", sub: "Overall GPU"),
                InspectorCard(label: "Renderer / Tiler", value: "\(t.gpuRendererPercent)% / \(t.gpuTilerPercent)%", sub: "Shader & geometry"),
                InspectorCard(label: "VRAM In Use", value: model.gpuMemorySummary.isEmpty ? "Unified" : model.gpuMemorySummary.replacingOccurrences(of: " VRAM", with: ""), sub: "Unified memory"),
                InspectorCard(label: "GPU Die Temp", value: model.gpuTempC > 0 ? "\(model.gpuTempC)°C" : "--", sub: "Apple Accelerator")
            ]
        case .ram:
            let r1 = t.topRAMApps.first
            let r2 = t.topRAMApps.dropFirst().first
            let r3 = t.topRAMApps.dropFirst(2).first
            return [
                InspectorCard(label: "App / Wired", value: String(format: "%.1f / %.1fG", t.memoryAppGB, t.memoryWiredGB), sub: String(format: "Comp %.1fG · Cache %.1fG", t.memoryCompressedGB, t.memoryCachedGB)),
                InspectorCard(label: r1?.name ?? "Top Memory 1", value: r1?.value ?? "--", sub: r1 != nil ? "Click to focus · × Force Quit" : "Highest RAM", app: r1),
                InspectorCard(label: r2?.name ?? "Top Memory 2", value: r2?.value ?? "--", sub: r2 != nil ? "Click to focus · × Force Quit" : "2nd highest", app: r2),
                InspectorCard(label: r3?.name ?? "Top Memory 3", value: r3?.value ?? "--", sub: r3 != nil ? "Click to focus · × Force Quit" : String(format: "of %.0f GB total", t.memoryTotalGB), app: r3)
            ]
        case .disk:
            return [
                InspectorCard(label: "SSD Used", value: String(format: "%.0f GB", t.diskUsedGB), sub: "\(t.diskPercent)% used"),
                InspectorCard(label: "SSD Available", value: String(format: "%.0f GB", t.diskFreeGB), sub: "APFS Purgeable incl."),
                InspectorCard(label: "Total Capacity", value: String(format: "%.0f GB", t.diskTotalGB), sub: "Root volume (/)"),
                InspectorCard(label: "File Cache", value: String(format: "%.1f GB", t.memoryCachedGB), sub: "RAM disk cache")
            ]
        case .fans:
            return [
                InspectorCard(label: "Cooling Speed", value: model.hasFans ? "\(model.fanRPM) RPM" : "0 RPM", sub: model.hasFans ? "\(model.fanPercent)% of max" : "Passive cooling"),
                InspectorCard(label: "Channels", value: model.hasFans ? (model.fanSummary.isEmpty ? "Active" : model.fanSummary) : "Fanless", sub: "AppleSMC"),
                InspectorCard(label: "Thermal State", value: t.thermalStateText, sub: "macOS pressure"),
                InspectorCard(label: "CPU / GPU Temp", value: "\(model.cpuTempC > 0 ? "\(model.cpuTempC)°C" : "--") / \(model.gpuTempC > 0 ? "\(model.gpuTempC)°C" : "--")", sub: "Die sensors")
            ]
        case .net:
            let sigText = t.wifiRSSI < 0 ? "\(t.wifiSignalPercent)% (\(t.wifiRSSI)dBm)" : "Active Link"
            let sigSub = t.wifiRSSI < 0 ? "Noise \(t.wifiNoise)dBm · SNR \(t.wifiRSSI - t.wifiNoise)dB" : "Wired / Local"
            let rateText = t.wifiTxRateMbps > 0 ? "\(t.wifiTxRateMbps) Mbps" : "↓\(t.netTotalDownText)"
            let rateSub = t.wifiBandSummary.isEmpty ? "↑\(t.netTotalUpText)" : t.wifiBandSummary
            let ipToCopy = t.localIPAddress.isEmpty ? t.netInterfaceSummary : t.localIPAddress
            let ipLabel = t.localIPAddress.isEmpty ? "Copied \(t.netInterfaceSummary)" : "Copied IP \(t.localIPAddress)"
            return [
                InspectorCard(label: "Down / Up", value: "↓\(model.netDownText)", sub: "↑\(model.netUpText) · Total ↓\(t.netTotalDownText)", copyValue: "↓\(model.netDownText) ↑\(model.netUpText) (Total ↓\(t.netTotalDownText) ↑\(t.netTotalUpText))", copyLabel: "Copied network throughput"),
                InspectorCard(label: "Wi-Fi Signal", value: sigText, sub: sigSub, copyValue: "\(sigText) · \(sigSub)", copyLabel: "Copied Wi-Fi signal stats"),
                InspectorCard(label: "Link Speed", value: rateText, sub: rateSub, copyValue: "\(rateText) · \(rateSub)", copyLabel: "Copied link speed"),
                InspectorCard(label: "Local IP", value: t.netInterfaceSummary, sub: "Click to copy IP · ↑\(t.netTotalUpText)", copyValue: ipToCopy, copyLabel: ipLabel, helpText: "Click to copy local IP address (\(ipToCopy))")
            ]
        case .temp:
            return [
                InspectorCard(label: "CPU Die", value: model.cpuTempC > 0 ? "\(model.cpuTempC)°C" : "--", sub: "P-Core max"),
                InspectorCard(label: "GPU Die", value: model.gpuTempC > 0 ? "\(model.gpuTempC)°C" : "--", sub: "Graphics max"),
                InspectorCard(label: "SoC Cluster", value: t.socTempC > 0 ? "\(t.socTempC)°C" : "--", sub: "Memory / SoC"),
                InspectorCard(label: "Battery Temp", value: t.batteryTempC > 0 ? "\(t.batteryTempC)°C" : "--", sub: "Thermal: \(t.thermalStateText)")
            ]
        case .battery:
            let btSummary = model.peripheralBatteries.first.map { "\($0.name): \($0.battery ?? "--")" } ?? "No BT audio"
            let btSub = model.peripheralBatteries.first?.breakdown ?? "Bluetooth"
            return [
                InspectorCard(label: "Mac Charge", value: "\(model.battery)%", sub: model.charging ? "AC Charging" : "On Battery"),
                InspectorCard(label: "Battery Temp", value: t.batteryTempC > 0 ? "\(t.batteryTempC)°C" : "--", sub: "Pack sensor"),
                InspectorCard(label: "Accessory 1", value: btSummary, sub: btSub),
                InspectorCard(label: "Accessory 2", value: model.peripheralBatteries.dropFirst().first.map { "\($0.name): \($0.battery ?? "--")" } ?? "None", sub: model.peripheralBatteries.dropFirst().first?.breakdown ?? "Bluetooth")
            ]
        }
    }

    private func bluetoothRow(_ dev: BluetoothDevice) -> some View {
        let pinned = model.prefs.showBluetoothBattery
        return ZStack(alignment: .topTrailing) {
            Button {
                selectedCategory = .battery
                model.feedback(.control)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: dev.symbol)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(tint)
                            .frame(width: 10)
                        Text(dev.name)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if let b = dev.battery {
                            Text(b)
                                .font(.system(size: 8, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(dev.isConnected ? tint : .gray)
                        }
                        Color.clear.frame(width: 11, height: 10)
                    }
                    Text(dev.breakdown ?? (dev.isConnected ? "Connected" : "In Case / Nearby"))
                        .font(.system(size: 7, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.gray)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 41)
                .background(Color.white.opacity(pinned ? 0.06 : 0.035), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(pinned ? tint.opacity(0.28) : Color.clear, lineWidth: 0.6)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("Click for battery details")

            Button {
                model.prefs.showBluetoothBattery.toggle()
                model.syncBluetoothMonitoring()
                model.feedback(.control)
            } label: {
                Image(systemName: pinned ? "eye.fill" : "eye.slash")
                    .font(.system(size: 7))
                    .foregroundStyle(pinned ? tint : .gray.opacity(0.5))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 3)
            .padding(.trailing, 3)
            .help(pinned ? "Shown in header · Click to hide" : "Hidden in header · Click to show")
        }
    }

    private func hardwareTile(icon: String, title: String, value: String, subtitle: String, fraction: Double, sparkline: [Double]?, color: Color, pinned: Bool, height: CGFloat = 50, onInspect: @escaping () -> Void, onTogglePin: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                onInspect()
                model.feedback(.control)
            } label: {
                ZStack(alignment: .bottom) {
                    if let sparkline, sparkline.count >= 2 {
                        SparklineShape(points: sparkline)
                            .stroke(color.opacity(0.28), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                            .frame(height: 15)
                            .padding(.horizontal, 4)
                            .padding(.bottom, 5)
                    }
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 3) {
                            Image(systemName: icon)
                                .font(.system(size: 8))
                                .foregroundStyle(color)
                                .frame(width: 9)
                            Text(title)
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 2)
                            Text(value)
                                .font(.system(size: 8, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Color.clear.frame(width: 11, height: 10)
                        }
                        Text(subtitle)
                            .font(.system(size: 7))
                            .monospacedDigit()
                            .foregroundStyle(.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.10))
                                Capsule().fill(color)
                                    .frame(width: max(3, geo.size.width * min(1, max(0, fraction))))
                            }
                        }
                        .frame(height: 3)
                    }
                    .padding(.horizontal, 5.5)
                    .frame(height: height)
                }
                .frame(height: height)
                .background(Color.white.opacity(pinned ? 0.06 : 0.035), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(pinned ? tint.opacity(0.28) : Color.clear, lineWidth: 0.6)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("Click for \(title) detail view")

            Button {
                onTogglePin()
                model.feedback(.control)
            } label: {
                Image(systemName: pinned ? "eye.fill" : "eye.slash")
                    .font(.system(size: 6.5))
                    .foregroundStyle(pinned ? tint : .gray.opacity(0.45))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 3)
            .padding(.trailing, 2)
            .help(pinned ? "Shown in header · Click to hide" : "Hidden in header · Click to show")
        }
        .frame(height: height)
    }
}

/// Native `NSMenu` button for process actions in `SystemTabView` so menu tracking keeps the notch panel held open.
struct SystemProcessMenuButton: NSViewRepresentable {
    let app: AppResourceUsage
    let onActivate: () -> Void
    let onReveal: () -> Void
    let onCopy: () -> Void
    let onQuit: () -> Void
    let onForceQuit: () -> Void
    let onActivityMonitor: () -> Void
    let hold: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.open(_:)))
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8.5, weight: .semibold))
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.parent = self
        button.toolTip = "Actions for \(app.name) (Quit, Force Quit, Reveal)"
        button.setAccessibilityLabel("Actions for \(app.name)")
    }

    final class Coordinator: NSObject {
        var parent: SystemProcessMenuButton

        init(parent: SystemProcessMenuButton) {
            self.parent = parent
        }

        @objc func open(_ sender: NSButton) {
            parent.hold(true)
            defer { parent.hold(false) }
            let menu = NSMenu(title: parent.app.name)
            menu.autoenablesItems = false

            let forceItem = menu.addItem(withTitle: "Force Quit \(parent.app.name)", action: #selector(forceQuit), keyEquivalent: "")
            forceItem.target = self
            let quitItem = menu.addItem(withTitle: "Quit \(parent.app.name)", action: #selector(quit), keyEquivalent: "")
            quitItem.target = self
            menu.addItem(.separator())

            let activateItem = menu.addItem(withTitle: "Activate \(parent.app.name)", action: #selector(activate), keyEquivalent: "")
            activateItem.target = self
            let revealItem = menu.addItem(withTitle: "Reveal App in Finder", action: #selector(reveal), keyEquivalent: "")
            revealItem.target = self
            let copyItem = menu.addItem(withTitle: "Copy “\(parent.app.name) (\(parent.app.value))”", action: #selector(copyUsage), keyEquivalent: "")
            copyItem.target = self
            menu.addItem(.separator())

            let monitorItem = menu.addItem(withTitle: "Open Activity Monitor", action: #selector(activityMonitor), keyEquivalent: "")
            monitorItem.target = self

            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
        }

        @objc func forceQuit() { parent.onForceQuit() }
        @objc func quit() { parent.onQuit() }
        @objc func activate() { parent.onActivate() }
        @objc func reveal() { parent.onReveal() }
        @objc func copyUsage() { parent.onCopy() }
        @objc func activityMonitor() { parent.onActivityMonitor() }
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
    var onCopyFile: (() -> Void)? = nil
    var onCopyPath: (() -> Void)? = nil
    var onExtract: (() -> Void)? = nil
    var onOCR: (() -> Void)? = nil
    let onAirDrop: () -> Void
    let onAddToShelf: () -> Void
    let onReveal: () -> Void
    var onTrash: (() -> Void)? = nil
    let onRemove: () -> Void

    @State private var copiedFile = false

    var body: some View {
        HStack(spacing: 6) {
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
            .help("Click to Quick Look preview · Right-click for actions · Drag to move")

            if let onExtract {
                Button(action: onExtract) {
                    Image(systemName: "archivebox")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 19, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Extract \(item.name) in Downloads")
                .accessibilityLabel("Extract \(item.name)")
            }

            if let onOCR {
                Button(action: onOCR) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 19, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy text from image (OCR)")
                .accessibilityLabel("Copy text from \(item.name)")
            }

            if let onCopyFile {
                Button {
                    onCopyFile()
                    copiedFile = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        copiedFile = false
                    }
                } label: {
                    Image(systemName: copiedFile ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(copiedFile ? tint : .gray)
                        .frame(width: 19, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy \(item.name) to Clipboard")
                .accessibilityLabel("Copy \(item.name)")
            }

            Button(action: onPreview) {
                Image(systemName: "eye")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.gray)
                    .frame(width: 19, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Quick Look \(item.name)")
            .accessibilityLabel("Quick Look \(item.name)")

            Button(action: onOpen) {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.gray)
                    .frame(width: 19, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(item.name)")
            .accessibilityLabel("Open \(item.name)")

            Button(action: onAddToShelf) {
                Image(systemName: inShelf ? "checkmark.rectangle.stack.fill" : "plus.rectangle.on.folder")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(inShelf ? tint : .gray)
                    .frame(width: 19, height: 20)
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
                    .frame(width: 19, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Reveal \(item.name) in Finder")
            .accessibilityLabel("Reveal \(item.name) in Finder")

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.gray)
                    .frame(width: 17, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss \(item.name)")
            .accessibilityLabel("Dismiss \(item.name)")
        }
        .padding(.horizontal, 6)
        .frame(height: 29)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
        .contextMenu {
            Button("Quick Look") { onPreview() }
            Button("Open") { onOpen() }
            Button("Reveal in Finder") { onReveal() }
            if let onExtract {
                Button("Extract Archive") { onExtract() }
            }
            if let onOCR {
                Button("Copy Text from Image (OCR)") { onOCR() }
            }
            Divider()
            if let onCopyFile {
                Button("Copy File") { onCopyFile() }
            }
            if let onCopyPath {
                Button("Copy File Path") { onCopyPath() }
            }
            if !inShelf {
                Button("Add to Shelf") { onAddToShelf() }
            }
            Button("Share via AirDrop…") { onAirDrop() }
            Divider()
            if let onTrash {
                Button("Move to Trash") { onTrash() }
            }
            Button("Dismiss from List") { onRemove() }
        }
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
    var onOCR: ((URL) -> Void)? = nil
    var onSaveToShelf: ((ClipboardEntry) -> Void)? = nil
    var onClean: ((ClipboardEntry) -> Void)? = nil
    var onFocusInput: (() -> Void)? = nil
    var focusRevision: Int = 0

    @State private var copied: UUID?
    @State private var ocrCopied: UUID?
    @State private var query = ""
    @State private var activeFilter: ClipboardRules.Filter = .all
    @State private var selectedID: UUID?
    @FocusState private var filterFocused: Bool

    private var entries: [ClipboardEntry] { store.entries }
    private var pinnedCount: Int { entries.filter(\.pinned).count }
    private var linksCount: Int { entries.filter { !$0.isImage && ClipboardRules.detectedURL(in: $0.text) != nil }.count }
    private var imagesCount: Int { entries.filter(\.isImage).count }
    private var visibleEntries: [ClipboardEntry] {
        ClipboardRules.filtered(entries, query: query, filter: activeFilter)
    }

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
                        Text(activeFilter != .all && query.isEmpty ? "No \(activeFilter.rawValue.lowercased()) items yet" : "No matches for “\(query)”")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                        Text(activeFilter == .pinned && query.isEmpty ? "Click the pin icon on any item to keep it at the top." : "Try another filter or a shorter keyword.")
                            .font(.system(size: 9)).foregroundStyle(.gray)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // Ticked so "4m ago" ages while the panel is open instead of
                    // freezing at whatever it said when the list was drawn.
                    TimelineView(.periodic(from: .now, by: 20)) { _ in
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { index, entry in
                                    row(entry, index: index)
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
                    Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && activeFilter == .all
                         ? "\(entries.count) kept\(pinnedCount > 0 ? " (\(pinnedCount) pinned)" : "") · 1–5 quick copy"
                         : "\(visibleEntries.count) of \(entries.count)")
                        .font(.system(size: 9)).foregroundStyle(.gray)
                    Spacer(minLength: 2)
                    Button("Clear") {
                        if entries.allSatisfy(\.pinned) {
                            store.clearAll()
                        } else {
                            store.clear()
                        }
                    }
                    .font(.system(size: 10))
                    .help(entries.contains(where: \.pinned) && !entries.allSatisfy(\.pinned) ? "Clear unpinned history (keeps pinned items)" : "Clear clipboard history")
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
            if pinnedCount > 0 || activeFilter == .pinned {
                filterChip(icon: "pin.fill", count: pinnedCount, filter: .pinned, help: "Show only pinned items (\(pinnedCount))")
            }
            if linksCount > 0 || activeFilter == .links {
                filterChip(icon: "link", count: linksCount, filter: .links, help: "Show only copied links (\(linksCount))")
            }
            if imagesCount > 0 || activeFilter == .images {
                filterChip(icon: "photo", count: imagesCount, filter: .images, help: "Show only copied images (\(imagesCount))")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 21)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        .onChange(of: query) { _, _ in
            selectedID = visibleEntries.first?.id
        }
        .onChange(of: activeFilter) { _, _ in
            if activeFilter == .pinned && pinnedCount == 0 { activeFilter = .all }
            if activeFilter == .links && linksCount == 0 { activeFilter = .all }
            if activeFilter == .images && imagesCount == 0 { activeFilter = .all }
            selectedID = visibleEntries.first?.id
        }
        .onChange(of: focusRevision) { _, _ in
            filterFocused = true
        }
    }

    private func filterChip(icon: String, count: Int, filter: ClipboardRules.Filter, help: String) -> some View {
        let isActive = activeFilter == filter
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                activeFilter = isActive ? .all : filter
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 7.5, weight: .bold))
                Text("\(count)")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(isActive ? .black : tint)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(isActive ? tint : tint.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(isActive ? "Show all clipboard items" : help)
        .accessibilityLabel("Toggle \(filter.rawValue.lowercased()) filter")
    }

    private func row(_ entry: ClipboardEntry, index: Int) -> some View {
        let hexSwatch = entry.isImage ? nil : ClipboardRules.detectedHexColor(in: entry.text)
        let webURL = entry.isImage ? nil : ClipboardRules.detectedURL(in: entry.text)
        let imageURL = store.imageURL(for: entry)
        return HStack(spacing: 7) {
            HStack(spacing: 6) {
                if index < 5 {
                    Text("\(index + 1)")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(selectedID == entry.id ? tint : .gray.opacity(0.75))
                        .frame(width: 13, height: 13)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 3.5))
                        .help("Press \(index + 1) or ⌥\(index + 1) to copy")
                }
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
                    onOCR?(imageURL)
                    ocrCopied = entry.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if ocrCopied == entry.id { ocrCopied = nil }
                    }
                } label: {
                    Image(systemName: ocrCopied == entry.id ? "checkmark" : "text.viewfinder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ocrCopied == entry.id ? tint : .gray)
                .help("Copy text from image (OCR)")
                .accessibilityLabel("Copy text from image")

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

            if !entry.isImage, let cleanSpec = ClipboardRules.smartClean(entry.text) {
                Button {
                    onClean?(entry)
                } label: {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(tint)
                .help("\(cleanSpec.label) & copy")
                .accessibilityLabel(cleanSpec.label)
            }

            if let onSaveToShelf {
                Button {
                    onSaveToShelf(entry)
                } label: {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.gray)
                .help("Save to Shelf as file")
                .accessibilityLabel("Save to Shelf")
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
        .contextMenu {
            Button("Copy") { copy(entry) }
            Button(entry.pinned ? "Unpin" : "Pin to Top") {
                store.togglePin(entry)
                if activeFilter == .pinned && entry.pinned && pinnedCount <= 1 {
                    activeFilter = .all
                }
            }
            if let imageURL {
                Button("Copy Text from Image (OCR)") { onOCR?(imageURL) }
                Button("Quick Look") { onPreview?(imageURL) }
            }
            if !entry.isImage, let cleanSpec = ClipboardRules.smartClean(entry.text) {
                Button("\(cleanSpec.label) & Copy") { onClean?(entry) }
            }
            if let webURL {
                Button("Open Link") { NSWorkspace.shared.open(webURL) }
            }
            if let onSaveToShelf {
                Button("Save to Shelf") { onSaveToShelf(entry) }
            }
            Divider()
            Button("Delete") { store.remove(entry) }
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

/// Downsampled in-memory thumbnail cache for Clipboard & Screenshots rows so 4K/5K PNGs are never
/// decoded at full resolution on the main thread when scrolling.
enum ThumbnailCache {
    private static let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 96
        return c
    }()
    private static let queue = DispatchQueue(label: "local.island.thumbnails", qos: .userInitiated, attributes: .concurrent)

    static func cached(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    static func load(url: URL, maxPixelSize: Int = 96, completion: @escaping (NSImage?) -> Void) {
        if let hit = cached(for: url) {
            completion(hit)
            return
        }
        queue.async {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            var result: NSImage?
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                result = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            } else {
                result = NSImage(contentsOf: url)
            }
            if let result {
                cache.setObject(result, forKey: url as NSURL)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }
}

/// A 34×24 picture for an image entry, loaded once via downsampled thumbnail cache.
struct ClipboardThumb: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image = image ?? ThumbnailCache.cached(for: url) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(.gray)
            }
        }
        .frame(width: 34, height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.12), lineWidth: 0.5) }
        .onAppear {
            if image == nil {
                ThumbnailCache.load(url: url) { loaded in image = loaded }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The section that lists what macOS saved for you. Off until asked, because reading a folder is
/// the person's decision — the button in the empty state is the whole permission story.
struct ScreenshotsTabView: View {
    @ObservedObject var store: ScreenshotStore
    let tint: Color
    var showHeader: Bool = true
    var inShelfCheck: ((URL) -> Bool)? = nil
    var onPreview: ((URL) -> Void)? = nil
    var onOCR: ((URL) -> Void)? = nil
    var onAddToShelf: ((URL) -> Void)? = nil
    var onAirDrop: ((URL) -> Void)? = nil
    var onTrash: ((ScreenshotItem) -> Void)? = nil

    @State private var hovered: String?
    @State private var copied: String?
    @State private var ocrCopied: String?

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
        VStack(spacing: 4) {
            Image(systemName: "camera.viewfinder").font(.system(size: 16)).foregroundStyle(tint)
            Text("Keep track of your screenshots.").font(.system(size: 11.5, weight: .semibold))
            Text("Island lists pictures named “Screenshot” in \(shortFolder) and keeps them on this Mac.")
                .font(.system(size: 8.5)).foregroundStyle(.gray).multilineTextAlignment(.center).lineLimit(1)
            Button {
                store.turnOn()
            } label: {
                Text("Show my screenshots")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(tint, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Read \(shortFolder). macOS may ask once for access.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 14)
    }

    private var denied: some View {
        VStack(spacing: 4) {
            Image(systemName: "lock").font(.system(size: 16)).foregroundStyle(.gray)
            Text("macOS won't hand over \(shortFolder).").font(.system(size: 11, weight: .medium)).lineLimit(1)
            Text("Allow Island in System Settings → Privacy & Security → Files and Folders, then try again.")
                .font(.system(size: 8.5)).foregroundStyle(.gray).multilineTextAlignment(.center).lineLimit(1)
            Button {
                store.retry()
            } label: {
                Text("Try again")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.16), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 14)
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Image(systemName: "camera.viewfinder").font(.system(size: 16)).foregroundStyle(.gray)
            Text("No screenshots yet.").font(.system(size: 11, weight: .medium))
            Text("New ones appear here as you take them.").font(.system(size: 8.5)).foregroundStyle(.gray)
            Button {
                store.reveal()
            } label: {
                Text("Show \(shortFolder)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.16), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        VStack(spacing: 3) {
            if showHeader {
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
            }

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
        let inShelf = inShelfCheck?(item.url) ?? false
        return HStack(spacing: 6) {
            HStack(spacing: 7) {
                ClipboardThumb(url: item.url)
                VStack(alignment: .leading, spacing: 1) {
                    Text(stamp).font(.system(size: 10.5)).lineLimit(1)
                    Text(detail(item)).font(.system(size: 8)).foregroundStyle(.gray).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { store.open(item) }
            .help("Open \(item.id)")

            if let onOCR {
                Button {
                    onOCR(item.url)
                    ocrCopied = item.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if ocrCopied == item.id { ocrCopied = nil }
                    }
                } label: {
                    Image(systemName: ocrCopied == item.id ? "checkmark" : "text.viewfinder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(ocrCopied == item.id ? tint : Color.gray)
                        .frame(width: 17, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy text from screenshot (OCR)").accessibilityLabel("Copy text from screenshot")
            }
            Button { copyItem(item) } label: {
                Image(systemName: copied == item.id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(copied == item.id ? tint : Color.gray)
                    .frame(width: 17, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy screenshot").accessibilityLabel("Copy screenshot")
            if let onAddToShelf {
                Button { onAddToShelf(item.url) } label: {
                    Image(systemName: inShelf ? "checkmark.circle.fill" : "tray.and.arrow.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(inShelf ? tint : Color.gray)
                        .frame(width: 17, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(inShelf)
                .help(inShelf ? "Already in Shelf" : "Add screenshot to Shelf")
                .accessibilityLabel(inShelf ? "Already in Shelf" : "Add screenshot to Shelf")
            }
            Button { onPreview?(item.url) } label: {
                Image(systemName: "eye").font(.system(size: 9.5, weight: .semibold))
                    .frame(width: 17, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.gray)
            .help("Quick Look").accessibilityLabel("Preview screenshot")
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .background(hovered == item.id ? Color.white.opacity(0.07) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .onHover { inside in
            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
        }
        .contextMenu {
            Button("Copy Screenshot") { copyItem(item) }
            if let onOCR {
                Button("Copy Text from Screenshot (OCR)") {
                    onOCR(item.url)
                    ocrCopied = item.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if ocrCopied == item.id { ocrCopied = nil }
                    }
                }
            }
            Button("Quick Look") { onPreview?(item.url) }
            Button("Open") { store.open(item) }
            Button("Reveal in Finder") { store.reveal(item) }
            Divider()
            if let onAddToShelf, !inShelf {
                Button("Add to Shelf") { onAddToShelf(item.url) }
            }
            if let onAirDrop {
                Button("Share via AirDrop…") { onAirDrop(item.url) }
            }
            if let onTrash {
                Divider()
                Button("Move to Trash") { onTrash(item) }
            }
        }
        .modifier(ClipboardImageDrag(url: item.url))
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
        switch model.compactPrimary.signal {
        case .playing:
            IslandCoverArt(model: model, tint: tint, size: 22)
        case .session:
            Image(systemName: model.session.running ? "timer" : "pause.fill")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(tint).frame(width: 25)
        case .urgentCalendar, .calendar:
            Image(systemName: "calendar").font(.system(size: 12, weight: .medium))
                .foregroundStyle(model.calendarUrgent ? .orange : tint).frame(width: 25)
        case .weather:
            Image(systemName: model.weatherSymbol).font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint).frame(width: 25)
        case .downloads, .mixer, nil:
            Image(systemName: model.awakeUntil != nil ? "cup.and.saucer.fill" : "waveform")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(tint).frame(width: 25)
        }
    }

    @ViewBuilder var trailing: some View {
        switch model.compactSecondary.signal {
        case .urgentCalendar:
            Text(model.calendarBadge).font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText()).foregroundStyle(.orange).frame(width: 25)
        case .session:
            HStack(spacing: 3) {
                Image(systemName: model.session.running ? "timer" : "pause.fill").font(.system(size: 8))
                Text(model.clock).font(.system(size: 9, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
            }.foregroundStyle(tint)
        case .playing:
            PlaybackVisualizer(style: "Bars", playing: model.playing, visible: true,
                               reduceMotion: prefs.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                               color: musicTint, spectrum: model.spectrum).frame(width: 25, height: 20)
        case .calendar:
            Text(model.calendarBadge).font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText()).foregroundStyle(tint).frame(width: 25)
        case .weather:
            Text(model.weatherTemperatureText).font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7).frame(width: 25)
        case .downloads:
            HStack(spacing: 3) {
                Image(systemName: "arrow.down").font(.system(size: 8, weight: .semibold))
                Text(model.leadDownload.flatMap {
                    DownloadRules.percentText(bytes: $0.bytes, total: $0.total)
                } ?? "…").font(.system(size: 9, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
            }.foregroundStyle(tint).frame(width: 25)
        case .mixer:
            Image(systemName: "slider.vertical.3").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint).frame(width: 25)
        case nil:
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
    /// Hovering another display's island follows the active island's hover mode; a click always
    /// opens the full panel.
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
            if model.showsCompactActivity {
                HStack(spacing: 0) {
                    CompactWingView(model: model, prefs: prefs, tint: tint, musicTint: musicTint, side: .leading)
                        .frame(width: wing, height: size.height)
                    Color.clear.frame(width: centreWidth)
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
            let target = IslandSurfaces.mirrorHoverTarget(
                hoverEnabled: prefs.hoverEnabled,
                hoverBounce: prefs.hoverBounce,
                hoverPreview: prefs.hoverPreview)
            guard target != .none else { return }
            let work = DispatchWorkItem {
                switch target {
                case .none: break
                case .preview: onPreview()
                case .full: onOpen()
                }
            }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + prefs.openDelay, execute: work)
        }
        .onTapGesture(perform: onOpen)
        .help("Island on \(placement.displayName)")
        .accessibilityLabel("Island on \(placement.displayName)")
        .accessibilityAddTraits(.isButton)
    }

    /// The width the active island would have on this display: the notch plus its two wings, or
    /// the 192pt pill when there is no notch to hang them from.
    private var pillWidth: CGFloat {
        IslandSurfaces.compactWidth(placement, showsActivity: model.showsCompactActivity,
                                    wingWidth: model.wingWidth)
    }

    private var centreWidth: CGFloat {
        placement.hasNotch ? placement.notchWidth : placement.compactWidth
    }

    private var wing: CGFloat {
        max(25, (pillWidth - centreWidth) / 2)
    }
}

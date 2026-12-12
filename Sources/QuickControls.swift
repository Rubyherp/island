import SwiftUI
import AppKit

extension IslandView {
    var previewStatusBar: some View {
        HStack(spacing: 0) {
            if model.presentation == .preview {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 10, weight: .medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: model.hasNotch ? model.nativeNotchWidth : 80)
                HStack(spacing: 8) {
                    if model.screenWatcher.isStreaming {
                        Button {
                            model.openTab(IslandTab.screenshots.rawValue)
                        } label: {
                            HStack(spacing: 3) {
                                Circle().fill(Color.red).frame(width: 4.5, height: 4.5)
                                Text("LIVE")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.red)
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.red.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Watching: \(model.screenWatcher.activeTarget?.name ?? "Window")")
                    }
                    if prefs.showCPU {
                        Text("\(model.cpuPercent)% CPU")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.gray.opacity(0.8))
                    }
                    if prefs.showGPU {
                        Text("\(model.gpuPercent)% GPU")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.gray.opacity(0.8))
                    }
                    if prefs.showRAM {
                        Text("\(model.memoryPercent)% RAM")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.gray.opacity(0.8))
                    }
                    if prefs.showFanSpeed && model.hasFans {
                        HStack(spacing: 2) {
                            Image(systemName: "fanblades.fill")
                                .font(.system(size: 8, weight: .medium))
                            Text("\(model.fanRPM)")
                                .font(.system(size: 9, weight: .medium)).monospacedDigit()
                        }
                        .foregroundStyle(.gray.opacity(0.8))
                    }
                    if prefs.showTemp && model.cpuTempC > 0 {
                        Text("\(model.cpuTempC)°C")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(model.cpuTempC >= 85 ? .orange : .gray.opacity(0.8))
                    }
                    if prefs.showNetwork {
                        Text("↓\(model.netDownText)")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.gray.opacity(0.8))
                    }
                    if prefs.showBluetoothBattery {
                        ForEach(model.peripheralBatteries.prefix(2)) { dev in
                            HStack(spacing: 2) {
                                Image(systemName: dev.symbol)
                                    .font(.system(size: 9, weight: .medium))
                                if let b = dev.battery {
                                    Text(b)
                                        .font(.system(size: 9, weight: .medium)).monospacedDigit()
                                }
                            }
                            .help("\(dev.name): \(dev.breakdown ?? dev.detail)")
                        }
                    }
                    if prefs.showBattery && model.hasBattery {
                        Label("\(model.battery)%", systemImage: model.charging ? "battery.100percent.bolt" : "battery.75percent")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .labelStyle(.titleAndIcon)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.foregroundStyle(.gray).padding(.horizontal, 12).frame(height: model.topInset)
    }
    var peekView: some View {
        let kind = PeekPlanner.kind(playing: model.playing,
                                    hasPlayer: !model.player.isEmpty,
                                    hasDownloads: !model.downloads.isEmpty,
                                    hasFocusActivity: model.session.hasActivity,
                                    hasCalendarPeek: prefs.calendarCompact && model.peekEvent != nil,
                                    calendarUrgent: model.calendarUrgent,
                                    isWatching: model.screenWatcher.isStreaming)
        return VStack(spacing: 10) {
            switch kind {
            case .watch:
                WatchPeekView(
                    watcher: model.screenWatcher,
                    tint: tint,
                    onSnapshot: {
                        model.screenWatcher.captureSnapshot { fileURL in
                            if let fileURL {
                                model.addFiles([fileURL])
                                model.feedback(.control)
                                model.showGestureHint("Copied window snapshot & added to Shelf")
                            }
                        }
                    },
                    onOCR: {
                        model.screenWatcher.extractTextFromLiveFrame(onText: { text in
                            if model.clipboard.recording { model.clipboard.record(text) }
                        }) { msg in
                            model.feedback(.control)
                            model.showGestureHint(msg)
                        }
                    }
                ) {
                    model.openTab(IslandTab.screenshots.rawValue)
                }
            case .download:
                if let item = model.downloads.first { downloadPeek(item) } else { musicPeek }
            case .focus:
                focusPeek
            case .calendar:
                if let event = model.peekEvent { calendarPeek(event) } else { musicPeek }
            case .music:
                musicPeek
            }
            HStack(spacing: 7) {
                HStack(spacing: 4) {
                    iconButton("backward.fill", title: "Previous track", color: .white) { model.media("previous track") }
                    iconButton(model.playing ? "pause.fill" : "play.fill", title: "Play or pause", color: .white) { model.media("playpause") }
                    iconButton("forward.fill", title: "Next track", color: .white) { model.media("next track") }
                }.disabled(model.player.isEmpty || model.mediaError)
                HStack(spacing: 3) {
                    iconButton(model.muted ? "speaker.slash.fill" : "speaker.wave.1.fill", title: model.muted ? "Unmute" : "Mute") { model.toggleMute() }
                    Slider(value: Binding(get: { model.volume }, set: { model.setVolume($0) }), in: 0...100, onEditingChanged: { model.interacting = $0 })
                        .controlSize(.mini).accessibilityLabel("Preview volume")
                }.disabled(!model.volumeAvailable).frame(minWidth: 80, maxWidth: .infinity)
                    .help(model.volumeAvailable ? "Volume: \(Int(model.volume))%" : "This output has a fixed volume")
                AudioOutputPicker(outputs: model.audioOutputs, model: model, iconOnly: true).frame(width: 26, height: 26)
                iconButton("chevron.up", title: "Collapse Island") { model.onCollapse?() }
            }.frame(height: 28)
        }.frame(maxWidth: .infinity)
    }
    func downloadPeek(_ item: DownloadItem) -> some View {
        let fraction = DownloadRules.fraction(bytes: item.bytes, total: item.total)
        let percent = DownloadRules.percentText(bytes: item.bytes, total: item.total) ?? DownloadRules.bytesText(item.bytes)
        let speed = DownloadRules.speedText(item.speed)
        let eta = DownloadRules.etaText(bytes: item.bytes, total: item.total, speed: item.speed)
        let detail = [percent, speed, eta].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 10) {
            Button { model.openTab(IslandTab.downloads.rawValue) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11).fill(tint.opacity(0.14))
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
                    }.frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        DownloadBar(fraction: fraction, tint: tint).frame(height: 4)
                        Text(detail).font(.system(size: 9)).foregroundStyle(.gray).monospacedDigit().lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            iconButton("arrow.up.left.and.arrow.down.right", title: "Open full panel", color: tint) { model.openTab(IslandTab.downloads.rawValue) }
                .background(model.hoveredExpand ? tint.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .onHover { model.hoverExpand(inside: $0) }
        }.frame(height: 46)
    }
    var focusPeek: some View {
        HStack(spacing: 10) {
            Button { model.openTab(IslandTab.focus.rawValue) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11).fill(tint.opacity(0.14))
                        Image(systemName: model.session.isBreak ? "cup.and.saucer.fill" : "timer")
                            .font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
                    }.frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.clock)
                            .font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(model.session.isBreak ? "Break in progress" : (model.activeFocusReminder?.displayTitle ?? (model.session.running ? "Focus session running" : "Focus paused")))
                            .font(.system(size: 9.5)).foregroundStyle(.gray).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { model.toggleTimer() } label: {
                Image(systemName: model.session.running ? "pause.fill" : "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.16), in: Circle())
                    .contentShape(Circle())
            }.buttonStyle(.plain).help(model.session.running ? "Pause timer" : "Resume timer")
            iconButton("arrow.up.left.and.arrow.down.right", title: "Open full panel", color: tint) { model.openTab(IslandTab.focus.rawValue) }
                .background(model.hoveredExpand ? tint.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .onHover { model.hoverExpand(inside: $0) }
        }.frame(height: 46)
    }
    /// The preview row stays mounted while the panel is closed, so its clock is only fast while
    /// audio is actually moving. Paused, the position is frozen and any lyric is fixed; a 0.1 s
    /// tick existed only to rebuild this row ten times a second for nothing.
    private var peekInterval: TimeInterval { model.playing ? 0.1 : 5 }
    var musicPeek: some View {
        TimelineView(.periodic(from: .now, by: peekInterval)) { context in
            let pos = model.playback.position(at: context.date, playing: model.playing)
            let activeLyric: String? = {
                guard let idx = model.activeLyricIndex(position: pos),
                      idx < model.currentLyrics.count,
                      model.currentLyrics[idx].isSynced else { return nil }
                let text = model.currentLyrics[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            }()
            HStack(spacing: 10) {
                playerArtwork(size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Button { model.openPlayer() } label: {
                        HStack(spacing: 4) {
                            Text(model.track).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            if activeLyric != nil && !model.artist.isEmpty {
                                Text("· \(model.artist)").font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain).help("Open \(model.playerDisplayName)")
                    ZStack(alignment: .leading) {
                        if let lyric = activeLyric {
                            Button {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                    model.mediaSubmode = .lyrics
                                }
                                model.openTab(IslandTab.music.rawValue)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "quote.bubble.fill")
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(musicTint)
                                    Text(lyric)
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(musicTint)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .help("Open live synchronized lyrics")
                            .id(lyric)
                            .transition(
                                .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .leading)),
                                    removal: .move(edge: .top).combined(with: .opacity)
                                )
                            )
                        } else {
                            Text(model.artist).font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
                                .transition(.opacity)
                        }
                    }
                    .frame(height: 14, alignment: .leading)
                    .clipped()
                    .animation(.spring(response: 0.42, dampingFraction: 0.85), value: activeLyric)
                }.frame(maxWidth: .infinity, alignment: .leading)
                favoriteButton
                iconButton("arrow.up.left.and.arrow.down.right", title: "Open full panel", color: tint) { model.onExpand?() }
                    .background(model.hoveredExpand ? tint.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .onHover { model.hoverExpand(inside: $0) }
            }.frame(height: 46)
        }
    }
    /// When no player is connected, the preview is more useful as a calendar glance than as an
    /// empty music control. Clicking the row opens the Calendar tab; the arrow still expands.
    func calendarPeek(_ event: CalendarEventSnapshot) -> some View {
        let now = Date()
        let join = CalendarPlanner.isJoinable(event, now: now) ? CalendarPlanner.meetingURL(for: event) : nil
        let progress = CalendarPlanner.runningProgress(for: event, now: now)
        return HStack(spacing: 8) {
            Button { model.openCalendarEvent(event) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11).fill((model.calendarUrgent ? Color.orange : tint).opacity(0.14))
                        Image(systemName: "calendar").font(.system(size: 19, weight: .medium))
                            .foregroundStyle(model.calendarUrgent ? .orange : tint)
                    }.frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.displayTitle).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        if let progress {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.12))
                                    Capsule().fill(tint).frame(width: max(4, geo.size.width * progress))
                                }
                            }
                            .frame(height: 3.5)
                        }
                        Text(calendarPeekDetail(event)).font(.system(size: 9.5)).foregroundStyle(.gray).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
                .help("Open event in Calendar")
                .accessibilityLabel("Next event: \(event.displayTitle), \(CalendarPlanner.relativeLabel(for: event, now: Date()))")
            if let join {
                Button("Join") { model.openMeeting(join) }
                    .buttonStyle(.plain).font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(model.calendarUrgent ? .orange : tint)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background((model.calendarUrgent ? Color.orange : tint).opacity(0.16), in: Capsule())
                    .help("Join meeting")
                    .accessibilityLabel("Join \(event.displayTitle)")
            }
            iconButton("arrow.up.left.and.arrow.down.right", title: "Open full panel", color: tint) { model.onExpand?() }
                .background(model.hoveredExpand ? tint.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .onHover { model.hoverExpand(inside: $0) }
        }.frame(height: 46)
    }
    func calendarPeekDetail(_ event: CalendarEventSnapshot) -> String {
        if event.allDay {
            return ["All day", event.calendarName].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        let now = Date()
        let time = event.isRunning(at: now) ? "Until \(CalendarPlanner.timeText(event.end))" : CalendarPlanner.timeText(event.start)
        return [time, CalendarPlanner.relativeLabel(for: event, now: now), event.calendarName]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var controlStrip: some View {
        HStack(spacing: 8) {
            if prefs.controls.isEmpty {
                Button("Add quick controls") { model.settingsSection = "Layout"; model.onSettings?() }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(tint)
            }
            ForEach(prefs.controls) { control in
                switch control {
                case .volume:
                    HStack(spacing: 5) {
                        iconButton(model.muted ? "speaker.slash.fill" : "speaker.wave.1.fill", title: model.muted ? "Unmute" : "Mute") { model.toggleMute() }.disabled(!model.volumeAvailable)
                        Slider(value: Binding(get: { model.volume }, set: { model.setVolume($0) }), in: 0...100, onEditingChanged: { model.interacting = $0 })
                            .controlSize(.mini).disabled(!model.volumeAvailable).accessibilityLabel("System volume")
                        Text(model.volumeAvailable ? "\(Int(model.volume))%" : "Fixed").font(.system(size: 9)).monospacedDigit().foregroundStyle(.gray).frame(width: 30)
                    }.frame(minWidth: 110, maxWidth: .infinity)
                case .output:
                    AudioOutputStripButton(outputs: model.audioOutputs, model: model, tint: tint)
                        .frame(width: 100, height: 24)
                case .focus:
                    iconButton("timer", title: "Open focus timer", color: model.session.hasActivity ? tint : .gray) { model.openTab(0) }
                case .awake:
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                            model.showingOutputMenu = false
                            model.showingAwakeMenu.toggle()
                        }
                        model.feedback(.control)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(model.awakeUntil != nil || model.showingAwakeMenu ? tint : .gray)
                                .frame(width: 23, height: 23)
                            if model.awakeUntil != nil {
                                Circle()
                                    .fill(tint)
                                    .frame(width: 4.5, height: 4.5)
                                    .offset(x: -2, y: 3)
                            }
                        }
                        .background(model.showingAwakeMenu ? tint.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(model.awakeUntil == nil ? "Keep Awake" : "Keep Awake (\(AwakeDuration.badgeText(minutes: model.awakeMinutes, indefinite: model.awakeIndefinite)) left)")
                    .accessibilityLabel("Keep Awake")
                case .shortcuts:
                    iconButton("square.stack.3d.up.fill", title: prefs.shortcutName.isEmpty ? "Choose an Apple Shortcut" : "Run \(prefs.shortcutName)") { model.runShortcut() }
                }
            }
            if !prefs.controls.contains(.volume) { Spacer(minLength: 0) }
            iconButton("slider.horizontal.3", title: "Customize quick controls") { model.settingsSection = "Layout"; model.onSettings?() }
        }
    }
}

struct KeepAwakeDropdown: View {
    @ObservedObject var model: IslandState
    let tint: Color
    @State private var hoveredID: Int?

    private var activeBadge: String {
        AwakeDuration.badgeText(minutes: model.awakeMinutes, indefinite: model.awakeIndefinite)
    }

    private let gridColumns = [
        GridItem(.flexible(minimum: 56), spacing: 5),
        GridItem(.flexible(minimum: 56), spacing: 5)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(tint)
                Text("KEEP AWAKE")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.gray)
                Spacer(minLength: 4)
                if model.awakeUntil != nil && !activeBadge.isEmpty {
                    Text(model.awakeIndefinite ? "∞" : "\(activeBadge) left")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }
            }
            .padding(.horizontal, 3)

            LazyVGrid(columns: gridColumns, spacing: 5) {
                ForEach([AwakeDuration.fifteen, .thirty, .sixty, .twoHours]) { duration in
                    pillTile(duration, title: shortTitle(duration))
                }
            }

            HStack(spacing: 5) {
                pillTile(.indefinite, title: "Indefinitely · ∞")
                if model.awakeUntil != nil {
                    Button {
                        model.stopAwake()
                        model.feedback(.control)
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                            model.showingAwakeMenu = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                            Text("Off")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(.orange.opacity(hoveredID == -99 ? 0.20 : 0.10),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.orange.opacity(0.35), lineWidth: 0.75)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hoveredID = -99 }
                        else if hoveredID == -99 { hoveredID = nil }
                    }
                }
            }
        }
        .padding(9)
        .frame(width: 176)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(white: 0.06).opacity(0.98))
                .shadow(color: .black.opacity(0.65), radius: 16, x: 0, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private func shortTitle(_ duration: AwakeDuration) -> String {
        switch duration {
        case .fifteen: return "15 min"
        case .thirty: return "30 min"
        case .sixty: return "1 hour"
        case .twoHours: return "2 hours"
        case .indefinite: return "Indefinitely"
        }
    }

    private func pillTile(_ duration: AwakeDuration, title: String) -> some View {
        let isSelected = model.awakeUntil != nil && model.awakeTargetMinutes == duration.rawValue
        let isHovered = hoveredID == duration.id
        return Button {
            model.startAwake(duration.rawValue)
            model.feedback(.control)
            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                model.showingAwakeMenu = false
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? .white : (isHovered ? .white : .white.opacity(0.80)))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .background(
                isSelected ? tint.opacity(0.24) : (isHovered ? .white.opacity(0.10) : .white.opacity(0.045)),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? tint.opacity(0.65) : .white.opacity(isHovered ? 0.16 : 0.06), lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hoveredID = duration.id }
            else if hoveredID == duration.id { hoveredID = nil }
        }
    }
}

struct AudioOutputStripButton: View {
    @ObservedObject var outputs: AudioOutputs
    @ObservedObject var model: IslandState
    let tint: Color

    var body: some View {
        let current = outputs.selected
        Button {
            outputs.refresh()
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                model.showingAwakeMenu = false
                model.showingOutputMenu.toggle()
            }
            model.feedback(.control)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: current?.symbol ?? "airplay.audio")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(model.showingOutputMenu ? tint : .gray)
                Text(current?.name ?? "Output")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(model.showingOutputMenu ? .white : .gray)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(model.showingOutputMenu ? tint.opacity(0.16) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Sound output: \(current?.name ?? "Choose a device")")
        .accessibilityLabel("Sound output: \(current?.name ?? "Choose a device")")
    }
}

struct AudioOutputDropdown: View {
    @ObservedObject var outputs: AudioOutputs
    @ObservedObject var model: IslandState
    let tint: Color
    @State private var hoveredID: UInt32?
    @State private var hoveredSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "airplay.audio")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(tint)
                Text("SOUND OUTPUT")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.gray)
                Spacer(minLength: 4)
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/PreferencePanes/Sound.prefPane"))
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                        model.showingOutputMenu = false
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(hoveredSettings ? .white : .gray)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open Sound Settings…")
                .accessibilityLabel("Open Sound Settings")
                .onHover { hoveredSettings = $0 }
            }
            .padding(.horizontal, 3)

            if outputs.devices.isEmpty {
                Text("No connected audio outputs")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.gray)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(outputs.devices.prefix(4))) { device in
                        deviceRow(device)
                    }
                }
            }
        }
        .padding(9)
        .frame(width: 196)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(white: 0.06).opacity(0.98))
                .shadow(color: .black.opacity(0.65), radius: 16, x: 0, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private func deviceRow(_ device: AudioOutput) -> some View {
        let isSelected = device.id == outputs.selectedID
        let isHovered = hoveredID == device.id
        return Button {
            if outputs.select(device) {
                model.feedback(.control)
                model.showGestureHint(device.name)
            } else {
                model.showGestureHint(outputs.error)
            }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                model.showingOutputMenu = false
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: device.symbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(isSelected ? tint : (isHovered ? .white : .gray))
                    .frame(width: 14)
                Text(device.name)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : (isHovered ? .white : .white.opacity(0.82)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if isSelected {
                    Circle()
                        .fill(tint)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                isSelected ? tint.opacity(0.20) : (isHovered ? .white.opacity(0.09) : .white.opacity(0.04)),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? tint.opacity(0.55) : .white.opacity(isHovered ? 0.14 : 0.05), lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hoveredID = device.id }
            else if hoveredID == device.id { hoveredID = nil }
        }
    }
}

struct SystemTelemetryDropdown: View {
    @ObservedObject var model: IslandState
    let tint: Color

    private let gridColumns = [
        GridItem(.flexible(minimum: 118), spacing: 5),
        GridItem(.flexible(minimum: 118), spacing: 5)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "cpu")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(tint)
                Text("SYSTEM & BATTERIES")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(.gray)
                Spacer(minLength: 4)
                Button {
                    model.telemetry.refreshCPU()
                    model.syncTelemetryFields()
                    model.bluetooth.refresh()
                    model.refreshBattery()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                .help("Refresh telemetry and batteries")
                Button {
                    model.showingTelemetryMenu = false
                    model.settingsSection = "Appearance"
                    model.onSettings?()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                .help("Configure visible metrics in Settings")
            }
            .padding(.horizontal, 2)

            LazyVGrid(columns: gridColumns, spacing: 5) {
                metricTile(
                    icon: "cpu.fill",
                    title: "CPU",
                    value: "\(model.cpuPercent)%",
                    subtitle: model.cpuTempC > 0 ? "\(model.cpuTempC)°C · Processor" : "Processor load",
                    fraction: Double(model.cpuPercent) / 100.0,
                    color: model.cpuPercent > 80 ? .orange : tint,
                    pinned: model.prefs.showCPU
                ) {
                    model.prefs.showCPU.toggle()
                }

                metricTile(
                    icon: "display",
                    title: "GPU",
                    value: "\(model.gpuPercent)%",
                    subtitle: model.gpuTempC > 0 ? "\(model.gpuTempC)°C · \(model.gpuMemorySummary.isEmpty ? "Graphics" : model.gpuMemorySummary)" : (model.gpuMemorySummary.isEmpty ? "Graphics" : model.gpuMemorySummary),
                    fraction: Double(model.gpuPercent) / 100.0,
                    color: model.gpuPercent > 80 ? .orange : tint,
                    pinned: model.prefs.showGPU
                ) {
                    model.prefs.showGPU.toggle()
                }

                metricTile(
                    icon: "memorychip",
                    title: "RAM",
                    value: "\(model.memoryPercent)%",
                    subtitle: model.memorySummary.isEmpty ? "Memory" : model.memorySummary,
                    fraction: Double(model.memoryPercent) / 100.0,
                    color: model.memoryPercent > 85 ? .orange : tint,
                    pinned: model.prefs.showRAM
                ) {
                    model.prefs.showRAM.toggle()
                }

                if model.hasFans {
                    metricTile(
                        icon: "fanblades.fill",
                        title: "Fans",
                        value: "\(model.fanRPM) RPM",
                        subtitle: model.fanSummary.isEmpty ? "Cooling" : model.fanSummary,
                        fraction: Double(model.fanPercent) / 100.0,
                        color: model.fanPercent > 80 ? .orange : tint,
                        pinned: model.prefs.showFanSpeed
                    ) {
                        model.prefs.showFanSpeed.toggle()
                    }
                } else if model.hasBattery {
                    macBatteryTile
                }
            }

            if model.hasFans && model.hasBattery && model.peripheralBatteries.isEmpty {
                macBatteryTile
            } else if model.hasFans && model.hasBattery && !model.peripheralBatteries.isEmpty {
                HStack(spacing: 5) {
                    macBatteryTile
                    if let firstDev = model.peripheralBatteries.first {
                        bluetoothTile(firstDev)
                    }
                }
            } else if !model.peripheralBatteries.isEmpty {
                ForEach(model.peripheralBatteries.prefix(1)) { dev in
                    bluetoothTile(dev)
                }
            }

            HStack(spacing: 5) {
                Button {
                    model.prefs.showTemp.toggle()
                    model.feedback(.control)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "thermometer.medium")
                            .font(.system(size: 7.5))
                            .foregroundStyle(model.prefs.showTemp ? tint : .gray)
                        Text(model.cpuTempC > 0 ? "Temp \(model.cpuTempC)°C" : "Temp")
                            .font(.system(size: 8, weight: .semibold)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(.white.opacity(0.9))
                        Image(systemName: model.prefs.showTemp ? "eye.fill" : "eye.slash")
                            .font(.system(size: 7))
                            .foregroundStyle(model.prefs.showTemp ? tint : .gray.opacity(0.5))
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 19)
                    .background(Color.white.opacity(model.prefs.showTemp ? 0.07 : 0.03), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Toggle CPU temperature in header")

                Button {
                    model.prefs.showNetwork.toggle()
                    model.feedback(.control)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "network")
                            .font(.system(size: 7.5))
                            .foregroundStyle(model.prefs.showNetwork ? tint : .gray)
                        Text("↓\(model.netDownText)")
                            .font(.system(size: 8, weight: .semibold)).monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(.white.opacity(0.9))
                        Image(systemName: model.prefs.showNetwork ? "eye.fill" : "eye.slash")
                            .font(.system(size: 7))
                            .foregroundStyle(model.prefs.showNetwork ? tint : .gray.opacity(0.5))
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 19)
                    .background(Color.white.opacity(model.prefs.showNetwork ? 0.07 : 0.03), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Toggle network speed in header")

                Spacer(minLength: 2)

                Button {
                    model.showingTelemetryMenu = false
                    model.selectTab(IslandTab.system.rawValue)
                } label: {
                    HStack(spacing: 2) {
                        Text("Charts")
                            .font(.system(size: 8, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 7, weight: .bold))
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 6)
                    .frame(height: 19)
                    .background(tint.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Open System tab with live sparklines")
            }
        }
        .padding(8)
        .frame(width: 288)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(white: 0.06).opacity(0.98))
                .shadow(color: .black.opacity(0.65), radius: 16, x: 0, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private var macBatteryTile: some View {
        metricTile(
            icon: model.charging ? "battery.100percent.bolt" : "battery.75percent",
            title: "Mac",
            value: "\(model.battery)%",
            subtitle: model.charging ? "Charging" : "On battery",
            fraction: Double(model.battery) / 100.0,
            color: model.battery <= 20 && !model.charging ? .orange : .green,
            pinned: model.prefs.showBattery
        ) {
            model.prefs.showBattery.toggle()
        }
    }

    private func bluetoothTile(_ dev: BluetoothDevice) -> some View {
        let pinned = model.prefs.showBluetoothBattery
        return Button {
            model.prefs.showBluetoothBattery.toggle()
            model.syncBluetoothMonitoring()
            model.feedback(.control)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: dev.symbol)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(tint)
                    Text(dev.name)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let b = dev.battery {
                        Text(b)
                            .font(.system(size: 8.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(dev.isConnected ? tint : .gray)
                    }
                    Image(systemName: pinned ? "eye.fill" : "eye.slash")
                        .font(.system(size: 7.5))
                        .foregroundStyle(pinned ? tint : .gray.opacity(0.5))
                }
                Text(dev.breakdown ?? (dev.isConnected ? "Connected" : "In Case / Nearby"))
                    .font(.system(size: 7.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.gray)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(pinned ? 0.06 : 0.03), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(pinned ? tint.opacity(0.28) : Color.clear, lineWidth: 0.6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(pinned ? "Bluetooth battery shown in header · Click to hide" : "Bluetooth battery hidden in header · Click to show")
    }

    private func metricTile(icon: String, title: String, value: String, subtitle: String, fraction: Double, color: Color, pinned: Bool, onToggle: @escaping () -> Void) -> some View {
        Button {
            onToggle()
            model.feedback(.control)
        } label: {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 8.5))
                        .foregroundStyle(color)
                        .frame(width: 11)
                    Text(title)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 2)
                    Text(value)
                        .font(.system(size: 8.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: pinned ? "eye.fill" : "eye.slash")
                        .font(.system(size: 7.5))
                        .foregroundStyle(pinned ? tint : .gray.opacity(0.5))
                }
                Text(subtitle)
                    .font(.system(size: 7.5))
                    .monospacedDigit()
                    .foregroundStyle(.gray)
                    .lineLimit(1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule().fill(color)
                            .frame(width: max(3, geo.size.width * min(1, max(0, fraction))))
                    }
                }
                .frame(height: 3.5)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.white.opacity(pinned ? 0.06 : 0.03), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(pinned ? tint.opacity(0.28) : Color.clear, lineWidth: 0.6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(pinned ? "Shown in header · Click to hide" : "Hidden in header · Click to show")
    }
}

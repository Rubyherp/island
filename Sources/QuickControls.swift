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
                }.frame(maxWidth: .infinity)
                Color.clear.frame(width: model.hasNotch ? model.nativeNotchWidth : 80)
                Group {
                    if prefs.showBattery && model.hasBattery {
                        Label("\(model.battery)%", systemImage: model.charging ? "battery.100percent.bolt" : "battery.75percent")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.8)
                    } else { Color.clear }
                }.frame(maxWidth: .infinity)
            }
        }.foregroundStyle(.gray).padding(.horizontal, 12).frame(height: model.topInset)
    }
    var peekView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                playerArtwork(size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Button { model.openPlayer() } label: { Text(model.track).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
                        .buttonStyle(.plain).help("Open \(model.playerDisplayName)")
                    Text(model.artist).font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                favoriteButton
                iconButton("arrow.up.left.and.arrow.down.right", title: "Open full panel", color: tint) { model.onExpand?() }
                    .background(model.hoveredExpand ? tint.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .onHover { model.hoverExpand(inside: $0) }
            }.frame(height: 46)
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
                    AudioOutputPicker(outputs: model.audioOutputs, model: model).frame(width: 100, height: 24)
                case .focus:
                    iconButton("timer", title: "Open focus timer", color: model.session.hasActivity ? tint : .gray) { model.openTab(0) }
                case .awake:
                    iconButton("cup.and.saucer.fill", title: model.awakeUntil == nil ? "Keep Awake for 30 minutes" : "Stop Keep Awake", color: model.awakeUntil != nil ? tint : .gray) {
                        if model.awakeUntil == nil { model.startAwake(30) } else { model.stopAwake() }
                        model.feedback(.control)
                    }
                case .notes:
                    iconButton("square.and.pencil", title: "Open quick note") { model.openTab(3) }
                case .shortcuts:
                    iconButton("square.stack.3d.up.fill", title: prefs.shortcutName.isEmpty ? "Choose an Apple Shortcut" : "Run \(prefs.shortcutName)") { model.runShortcut() }
                }
            }
            if !prefs.controls.contains(.volume) { Spacer(minLength: 0) }
            iconButton("slider.horizontal.3", title: "Customize quick controls") { model.settingsSection = "Layout"; model.onSettings?() }
        }
    }
}

import AppKit
import SwiftUI
import Combine

struct SettingsView: View {
    @ObservedObject var model: IslandState
    @ObservedObject var prefs: Preferences
    /// Trust is granted outside the app, so the pane polls it instead of claiming a stale answer.
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    /// Re-reads the live diagnostics on the same tick as trust, so an open pane never shows
    /// yesterday's answer.
    @State private var diagnosticsAt = Date()
    @State private var copiedAt: Date?
    private let trustTicker = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
    private let sections: [(String, String, Color)] = [
        ("General", "slider.horizontal.3", .blue),
        ("Appearance", "paintpalette.fill", .purple),
        ("Layout", "square.grid.2x2.fill", .indigo),
        ("Now Playing", "music.note", .pink),
        ("Calendar", "calendar", .red),
        ("Weather", "cloud.sun.fill", .teal),
        ("Reminders", "checklist", .green),
        ("Gestures", "hand.draw.fill", .cyan),
        ("Haptics", "waveform.path", .orange),
        ("Focus & Shelf", "square.stack.3d.up.fill", .green),
        ("Diagnostics", "stethoscope", .mint),
        ("About", "info.circle.fill", .gray)
    ]
    var body: some View {
        ZStack {
            Color(red: 0.055, green: 0.059, blue: 0.071)
            RadialGradient(colors: [prefs.color.opacity(0.16), .clear], center: UnitPoint(x: 0.82, y: -0.08), startRadius: 0, endRadius: 420)
            HStack(spacing: 0) {
                sidebar
                Rectangle().fill(.white.opacity(0.07)).frame(width: 1)
                VStack(alignment: .leading, spacing: 0) {
                    settingsHeader
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if model.settingsSection == "Appearance" || model.settingsSection == "General" { preview }
                            contents
                        }.padding(.horizontal, 30).padding(.bottom, 28)
                    }.id(model.settingsSection)
                    HStack(spacing: 7) {
                        Circle().fill(prefs.color).frame(width: 6, height: 6).shadow(color: prefs.color.opacity(0.7), radius: 4)
                        Text("Changes apply instantly").font(.system(size: 10, weight: .medium))
                        Spacer()
                        Image(systemName: "lock.fill").font(.system(size: 8))
                        Text("Stored on this Mac").font(.system(size: 10))
                    }.foregroundStyle(.secondary).padding(.horizontal, 30).padding(.vertical, 15)
                        .background(.black.opacity(0.12))
                        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.055)).frame(height: 1) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.frame(width: 840, height: 640)
            .environment(\.colorScheme, .dark).tint(prefs.color)
    }
    var settingsHeader: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("SETTINGS  /  \(model.settingsSection.uppercased())")
                    .font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(prefs.color.opacity(0.8))
                Text(model.settingsSection).font(.system(size: 28, weight: .bold, design: .rounded))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous).fill(prefs.theme.gradient).opacity(0.16)
                RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(prefs.color.opacity(0.24))
                Image(systemName: sections.first(where: { $0.0 == model.settingsSection })?.1 ?? "gearshape")
                    .font(.system(size: 22, weight: .medium)).foregroundStyle(prefs.theme.gradient)
            }.frame(width: 58, height: 58).shadow(color: prefs.color.opacity(0.12), radius: 18)
        }.padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 22)
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 42, height: 42)
                    .shadow(color: prefs.color.opacity(0.18), radius: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Island").font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("Your space, your way").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 27)
            Text("PREFERENCES").font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(.tertiary).padding(.horizontal, 22).padding(.bottom, 9)
            ForEach(sections, id: \.0) { title, icon, color in
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        model.settingsSection = title
                    }
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(model.settingsSection == title ? .white : color)
                            .frame(width: 28, height: 28)
                            .background(model.settingsSection == title ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(0.12)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(title).font(.system(size: 12, weight: model.settingsSection == title ? .semibold : .regular))
                        Spacer()
                        if let badge = sidebarBadge(for: title), model.settingsSection != title {
                            Text(badge)
                                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.white.opacity(0.06), in: Capsule())
                        }
                        if model.settingsSection == title {
                            Circle().fill(prefs.color).frame(width: 5, height: 5).shadow(color: prefs.color, radius: 3)
                        }
                    }.padding(.horizontal, 10).padding(.vertical, 5)
                        .background(model.settingsSection == title ? .white.opacity(0.085) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(model.settingsSection == title ? .white.opacity(0.07) : .clear))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 10).padding(.bottom, 1)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 5) {
                Text("ISLAND \(AppInfo.identity)").font(.system(size: 9, weight: .semibold)).tracking(1.6)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text("Local. Quiet. Yours.").font(.system(size: 10))
            }.foregroundStyle(.secondary).padding(.horizontal, 22).padding(.bottom, 20)
        }.frame(width: 222).frame(maxHeight: .infinity)
            .background(.black.opacity(0.18))
    }
    var subtitle: String {
        switch model.settingsSection {
        case "Appearance": return "A small space. Your own style."
        case "Layout": return "Your controls, in your order."
        case "Now Playing": return "Your music, always within reach."
        case "Calendar": return "What's next, without leaving the notch."
        case "Weather": return "Your sky, without leaving the notch."
        case "Reminders": return "What's due, without opening Reminders."
        case "Gestures": return "A swipe, a scroll, and you're in control."
        case "Haptics": return "Subtle feedback you can feel."
        case "Focus & Shelf": return "Keep your time, files, and downloads close."
        case "Diagnostics": return "What Island is doing, in plain words."
        case "About": return "The build you have, and the one that exists."
        default: return "Fine-tune how Island fits into your day."
        }
    }
    func sidebarBadge(for section: String) -> String? {
        switch section {
        case "Calendar": return model.calendarAccess == .granted ? "On" : nil
        case "Reminders": return model.reminderAccess == .granted ? "On" : nil
        case "Weather": return model.weather.map { _ in prefs.weatherCity.name }
        case "Focus & Shelf": return model.files.isEmpty ? nil : "\(model.files.count)"
        default: return nil
        }
    }
    /// Prompts for Accessibility once, then opens the exact pane so the toggle is one click away.
    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacyPane("Privacy_Accessibility")
    }
    /// Deep-links to one Privacy & Security pane by its anchor (Accessibility, Automation, …).
    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
    /// A rebuild changes the binary hash, so a granted app can stop matching with the switch still on.
    var grantHint: HUDGrantHint {
        HUDGrantHint.state(trusted: accessibilityTrusted, grantedBefore: prefs.accessibilityGrantedBefore)
    }
    var grantDetail: String {
        switch grantHint {
        case .granted: return "Granted. Press a volume key to try it."
        case .neverGranted: return "Required to intercept the keys. Without it, macOS keeps its own HUD."
        case .lostAfterRebuild: return "This build is a different binary, so the earlier approval no longer matches — even though Island still appears in the list with its switch on. Remove Island with −, then add it again with +."
        }
    }
    var calendarGrantDetail: String {
        switch model.calendarAccess {
        case .granted: return "Granted. Island reads events and never writes to them."
        case .notDetermined: return "Island has not asked yet. Access is read-only."
        case .denied: return "Off in System Settings → Privacy & Security → Calendars."
        }
    }
    var calendarGrantButton: String {
        switch model.calendarAccess {
        case .granted: return "Open Calendar"
        case .notDetermined: return "Connect Calendar"
        case .denied: return "Open Settings"
        }
    }
    var calendarSummary: String {
        guard model.calendarAccess == .granted else { return "Connect your calendar to see what's next." }
        if model.upcomingEvents.isEmpty { return "Nothing scheduled in the next three days." }
        let count = model.upcomingEvents.count
        return "\(count) upcoming event\(count == 1 ? "" : "s") in the tab."
    }
    func calendarRow(_ calendar: CalendarInfo) -> some View {
        HStack(spacing: 9) {
            Circle().fill(Color(calendarHex: calendar.colorHex)).frame(width: 7, height: 7)
            Toggle(calendar.title, isOn: Binding(get: { !prefs.hiddenCalendarIDs.contains(calendar.id) }, set: { enabled in
                var hidden = Set(prefs.hiddenCalendarIDs)
                if enabled { hidden.remove(calendar.id) } else { hidden.insert(calendar.id) }
                prefs.hiddenCalendarIDs = hidden.sorted()
            })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 6)
            Text(calendar.isBirthday ? "Birthdays" : calendar.source)
                .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
    var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [prefs.theme.start.opacity(0.18), .white.opacity(0.035), .black.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(prefs.theme.end.opacity(0.16)).frame(width: 190, height: 190).blur(radius: 45).offset(x: 235, y: -65)
            VStack(spacing: 14) {
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(prefs.color).frame(width: 6, height: 6)
                        Text("LIVE PREVIEW").font(.system(size: 8, weight: .semibold)).tracking(1.4)
                    }.foregroundStyle(.secondary)
                    Spacer()
                    Text(prefs.accent).font(.system(size: 9, weight: .medium)).foregroundStyle(prefs.color)
                        .padding(.horizontal, 9).padding(.vertical, 5).background(prefs.color.opacity(0.1), in: Capsule())
                }
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.26))
                        .frame(width: model.compactWidth + 60, height: model.topInset + 28)
                    UnevenRoundedRectangle(bottomLeadingRadius: 15, bottomTrailingRadius: 15).fill(.black)
                        .frame(width: model.compactWidth, height: model.topInset)
                        .shadow(color: prefs.color.opacity(0.15), radius: 14, y: 6)
                    if prefs.theme.motif == .catEars && model.hasNotch {
                        HStack(spacing: model.nativeNotchWidth) {
                            EarCap().fill(prefs.theme.gradient).opacity(0.9).frame(width: 16, height: 11)
                            EarCap().fill(prefs.theme.gradient).opacity(0.9).scaleEffect(x: -1, y: 1).frame(width: 16, height: 11)
                        }
                        .scaleEffect(0.6)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .frame(width: model.compactWidth + 60, height: model.topInset + 28, alignment: .top)
                Text(model.hasNotch ? "MATCHED TO YOUR MAC'S NOTCH" : "YOUR ISLAND")
                    .font(.system(size: 8, weight: .medium)).tracking(1.8).foregroundStyle(.secondary)
            }
            .padding(18)
        }.frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.07)))
    }
    @ViewBuilder var contents: some View {
        switch model.settingsSection {
        case "Layout": layoutSettings
        case "Diagnostics": diagnosticsSettings
        case "About": aboutSettings
        case "Appearance":
            card("PERSONALIZATION") {
                row("Accent color", detail: "Used for controls, highlights, and your notch.") {
                    Picker("Accent color", selection: $prefs.accent) { ForEach(["Mint", "Lilac", "Sky", "Peach", "Cozy Cat", "Midnight Aurora"], id: \.self) { Text($0) } }.labelsHidden().frame(width: 140)
                }
                Divider()
                row("Display", detail: "Where the panel opens. Using another display's island moves it there until you come back.") {
                    Picker("Display", selection: $prefs.screenID) {
                        Text("Automatic").tag("auto")
                        ForEach(NSScreen.screens, id: \.self) { Text($0.localizedName).tag(AppDelegate.id($0)) }
                    }.labelsHidden().frame(width: 150)
                }
                Divider()
                toggle("An island on every display", detail: NSScreen.screens.count > 1
                    ? "Every other screen keeps a pill that opens the panel there. Brightness overlays stay on the built-in screen; volume follows the pointer."
                    : "Every other screen keeps a pill that opens the panel there. Only one display is connected, so this does nothing yet.",
                       value: $prefs.islandsOnEveryDisplay)
                Divider()
                toggle("Activity beside the notch", detail: "Small artwork and audio bars stay visible while music plays. Idle width still matches your notch.", value: $prefs.compactActivity)
            }
            card("HARDWARE & BATTERIES") {
                toggle("Mac battery percentage", detail: "Show built-in battery charge status in the header and hover preview.", value: $prefs.showBattery)
                Divider()
                toggle("AirPods & Bluetooth batteries", detail: "Show connected or nearby accessory battery levels (L/R/Case) in the header and preview.", value: $prefs.showBluetoothBattery)
                Divider()
                toggle("CPU load", detail: "Show live processor usage percentage inline in the header and preview.", value: $prefs.showCPU)
                Divider()
                toggle("GPU load", detail: "Show live graphics utilization percentage inline in the header and preview.", value: $prefs.showGPU)
                Divider()
                toggle("Memory (RAM)", detail: "Show system memory usage percentage inline in the header and preview.", value: $prefs.showRAM)
                Divider()
                toggle("Fan speed (RPM)", detail: model.hasFans ? "Show cooling fan RPM inline in the header and preview." : "Show cooling fan RPM inline when supported by your Mac.", value: $prefs.showFanSpeed)
                Divider()
                toggle("CPU temperature (°C)", detail: "Show live processor die temperature inline in the header and preview.", value: $prefs.showTemp)
                Divider()
                toggle("Network throughput (↓/↑)", detail: "Show live network download speed inline in the header and preview.", value: $prefs.showNetwork)
            }
            card("SYSTEM HUD") {
                toggle("Island HUDs", detail: "Volume, mute, brightness, battery, and Bluetooth draw Island’s overlay. Volume, mute, and brightness keys need Accessibility; Island applies those changes itself.", value: $prefs.systemHUD)
                Divider()
                row("Accessibility access", detail: grantDetail) {
                    Button(grantHint == .granted || grantHint == .lostAfterRebuild ? "Open Settings" : "Grant access") {
                        if grantHint == .lostAfterRebuild { openPrivacyPane("Privacy_Accessibility") } else { requestAccessibility() }
                    }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                }
                Divider()
                row("Brightness", detail: SystemBrightness.supported ? "Applies to the built-in display. External monitors keep their own controls." : "This display does not report a writable brightness.") {
                    Toggle("Brightness", isOn: $prefs.hudBrightness).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(!prefs.systemHUD || !SystemBrightness.supported)
                }
                Text("Battery and Bluetooth overlays need no extra permission.").font(.system(size: 10)).foregroundStyle(.secondary)
                Button("Preview volume overlay") { model.showHUD(.volume(model.volume, muted: model.muted)) }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(prefs.color)
                    .disabled(!prefs.systemHUD)
            }.onReceive(trustTicker) { _ in
                let trusted = AXIsProcessTrusted()
                if trusted != accessibilityTrusted { accessibilityTrusted = trusted }
            }
            card("MOTION") {
                toggle("Reduce motion", detail: "System Reduce Motion is respected too.", value: $prefs.reduceMotion)
                Divider()
                seconds("Animation duration", value: $prefs.animationSpeed, range: 0...0.5)
                Text("Set to zero for an instant resize.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        case "Now Playing":
            card("SOUND OUTPUT") {
                row("Playback device", detail: "Also available beside the volume slider in every tab.") {
                    AudioOutputPicker(outputs: model.audioOutputs, model: model).frame(width: 170, height: 26)
                }
                Text("Choose a connected output. Each device keeps its own volume; some displays and digital outputs use hardware volume controls.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            card("VISUALIZER") {
                toggle("Beat-reactive audio", detail: "Analyze only the selected music player. Requires macOS audio-recording permission.", value: $prefs.beatReactive)
                Divider()
                toggle("Album-reactive color", detail: "Tint the audio visualizer with the current album artwork’s palette.", value: $prefs.artworkAdaptiveTint)
                Divider()
                row("Visualizer style", detail: "Responds to live frequency levels. Silence stays still; Reduce Motion is respected.") {
                    Picker("Visualizer style", selection: $prefs.visualizerStyle) {
                        ForEach(["Bars", "Wave", "Dots", "Off"], id: \.self) { Text($0) }
                    }.labelsHidden().frame(width: 100)
                }
                Text("Firefox visualization includes audio from all Firefox tabs, including private tabs if they are playing. Other apps and the microphone are excluded.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                AudioSpectrumStatus(spectrum: model.spectrum) {
                    model.spectrum.retry(); model.syncAudio()
                }
                Text("Audio is analyzed in memory, never saved or uploaded. Your microphone and other apps are not captured. Protected playback may not supply audio.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            card("PLAYER") {
                row("Preferred player", detail: "Automatic prefers playing YouTube tabs, then Spotify or Music. Firefox requires the companion extension.") {
                    Picker("Preferred player", selection: $prefs.preferredPlayer) { ForEach(["Automatic", "Music", "Spotify", "Firefox"], id: \.self) { Text($0 == "Music" ? "Apple Music" : $0).tag($0) } }.labelsHidden().frame(width: 125)
                }
                Divider()
                row("Automation access", detail: "macOS asks before Island may read or control Music or Spotify. If playback reports “Player access unavailable”, grant it here.") {
                    Button("Open Automation") { openPrivacyPane("Privacy_Automation") }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                }
            }
            card("MUSIC AT A GLANCE") {
                info("photo", "Album artwork", "Artwork and audio bars appear beside the notch during playback. Idle width still matches your Mac’s notch.")
                Divider()
                info("bolt.fill", "Live updates", "Track-change events refresh the panel, with polling as a fallback.")
                Divider()
                info("hand.draw", "Control with your trackpad", "Scroll for volume and swipe to skip. Customize the controls in Gestures.")
                Button("Configure gestures →") { model.settingsSection = "Gestures" }.buttonStyle(.plain).foregroundStyle(prefs.color).font(.system(size: 12, weight: .medium))
            }
        case "Calendar":
            card("CALENDAR ACCESS") {
                row("Access", detail: calendarGrantDetail) {
                    Button(calendarGrantButton) { model.requestCalendarAccess() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                }
                Divider()
                info("lock.fill", "Read-only", "Island reads event titles, times, and locations to show what's next. It never creates, edits, or deletes events.")
            }
            card("CALENDARS") {
                if model.calendarAccess != .granted {
                    Text("Connect your calendar to choose which calendars appear.").font(.system(size: 10)).foregroundStyle(.secondary)
                } else if model.calendarInfo.isEmpty {
                    Text("No calendars found.").font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    ForEach(model.calendarInfo) { calendar in calendarRow(calendar) }
                }
                Text("Birthdays start hidden. Turning a calendar off only hides it from Island; Calendar itself is unchanged.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            card("IN THE NOTCH") {
                toggle("Next event in the notch", detail: "Show a small calendar icon and countdown beside the collapsed notch for events within the hour, and the next event in the hover preview.", value: $prefs.calendarCompact)
                Divider()
                toggle("Meeting alert", detail: "A brief activity card before an event starts. Click it to open that event in Calendar.", value: $prefs.calendarAlerts)
                row("Alert lead", detail: "How early the activity card appears.") {
                    Picker("Alert lead", selection: $prefs.calendarLeadMinutes) {
                        ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
                    }.labelsHidden().frame(width: 100)
                        .disabled(!prefs.calendarAlerts)
                }
            }
            card("WHAT IT READS") {
                info("calendar", "The calendars you choose", "Every calendar enabled in Calendar is listed above. Turning one off hides it from Island without changing Calendar.")
                Divider()
                info("clock", "Next three events", calendarSummary)
            }
        case "Weather":
            weatherSettings
        case "Reminders":
            reminderSettings
        case "Gestures":
            card("MUSIC CONTROLS") {
                toggle("Scroll to adjust volume", detail: "Two fingers up or down over the music area.", value: $prefs.scrollVolume)
                Divider()
                toggle("Swipe to skip tracks", detail: "Swipe right for next; left for previous.", value: $prefs.swipeTracks)
                Divider()
                toggle("Use gestures when collapsed", detail: "Keep the pointer over the compact notch.", value: $prefs.compactGestures)
            }
            card("FEEL & DIRECTION") {
                row("Sensitivity", detail: "Lower values make gestures more deliberate.") {
                    Slider(value: $prefs.gestureSensitivity, in: 0.4...2, step: 0.1).frame(width: 130)
                    Text(String(format: "%.1f×", prefs.gestureSensitivity)).font(.system(size: 10)).monospacedDigit().frame(width: 30)
                }
                Divider()
                toggle("Reverse volume scrolling", detail: "Flip the up/down mapping.", value: $prefs.reverseVolume)
                Divider()
                toggle("Reverse track swipes", detail: "Flip the left/right mapping.", value: $prefs.reverseTracks)
            }
            Text("Gestures work only over Island. Shelf and Settings keep their normal scrolling. Momentum is ignored, with one track change per swipe.").font(.system(size: 11)).foregroundStyle(.secondary)
        case "Haptics":
            card("TRACKPAD FEEDBACK") {
                toggle("Enable haptics", detail: "Feel feedback on a compatible Force Touch trackpad.", value: $prefs.hapticsEnabled)
                Divider()
                row("Feedback style", detail: "Choose a native macOS haptic pattern.") {
                    Picker("Feedback style", selection: $prefs.hapticStyle) { ForEach(["Subtle", "Crisp", "Firm"], id: \.self) { Text($0) } }.labelsHidden().frame(width: 105)
                }.disabled(!prefs.hapticsEnabled)
            }
            card("WHEN TO RESPOND") {
                toggle("Expand and collapse", detail: "A tap when the full panel opens or closes. The hover preview stays silent.", value: $prefs.hapticExpansion)
                Divider()
                toggle("Tabs and controls", detail: "Feedback for tabs, timers, mute, and playback.", value: $prefs.hapticControls)
                Divider()
                toggle("Volume steps", detail: "A subtle tick at each five-percent boundary.", value: $prefs.hapticVolume)
            }.disabled(!prefs.hapticsEnabled)
            Text("macOS controls the physical feedback. Unsupported mice and trackpads remain silent; no sound is substituted.").font(.system(size: 11)).foregroundStyle(.secondary)
        case "Focus & Shelf":
            card("QUICK PRESETS") {
                Text("Name your three shortcuts and choose their duration. Selecting one resets the timer, ready to start.").font(.system(size: 10)).foregroundStyle(.secondary)
                ForEach(prefs.focusPresets.indices, id: \.self) { index in
                    HStack(spacing: 12) {
                        TextField("Preset name", text: Binding(get: { prefs.focusPresets[index].name }, set: { prefs.updatePreset(index, name: $0) }))
                            .textFieldStyle(.roundedBorder).accessibilityLabel("Preset \(index + 1) name")
                        Stepper(value: Binding(get: { prefs.focusPresets[index].minutes }, set: { prefs.updatePreset(index, minutes: $0) }), in: 1...180) {
                            Text("\(prefs.focusPresets[index].minutes) min").monospacedDigit()
                        }.frame(width: 105).accessibilityLabel("Preset \(index + 1) minutes")
                    }.font(.system(size: 11))
                }
            }
            card("FOCUS") {
                row("Default session", detail: "Used when resetting the focus timer.") {
                    Stepper(value: $prefs.focusMinutes, in: 1...120) { Text("\(prefs.focusMinutes) min").monospacedDigit() }.frame(width: 115)
                }
                Divider()
                toggle("Completion sound", detail: "Play a sound when your session finishes.", value: $prefs.sound)
            }
            card("FILES & CLIPBOARD") {
                toggle("Remember the shelf", detail: "Restore file shortcuts after quitting Island.", value: $prefs.rememberFiles)
                Divider()
                toggle("Clipboard history", detail: "Keep what you copy in the Clipboard section, with instant search and arrow-key navigation. Stored on this Mac only, off by default.", value: Binding(
                    get: { prefs.clipboardHistory },
                    set: { wanted in if wanted != prefs.clipboardHistory { model.toggleClipboardHistory() } }))
                Divider()
                toggle("Paste on click", detail: "Paste the clicked entry into the active app (requires Accessibility). Hold Option to copy only.", value: $prefs.clipboardPaste)
                    .disabled(!prefs.clipboardHistory)
                Divider()
                info("airdrop", "Drop to Shelf or AirDrop", "Drag any file toward the top notch to reveal the split Shelf and AirDrop drop zones.")
                Divider()
                info("lock.fill", "Saved on this Mac", "Settings, clipboard, and timer state stay local. Removing a shelf shortcut never deletes the original file.")
            }
            card("DOWNLOADS") {
                toggle("Add finished downloads to Shelf", detail: "Automatically place newly completed browser downloads from ~/Downloads onto your Shelf.", value: $prefs.downloadsAutoShelf)
                Divider()
                row("Recent downloads", detail: "\(model.downloads.count) in progress · \(model.completedDownloads.count) recently finished in the Downloads tab.") {
                    Button("Clear finished") { model.clearCompletedDownloads() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(prefs.color)
                        .disabled(model.completedDownloads.isEmpty)
                }
            }
        default:
            card("INTERACTION") {
                toggle("Open on hover", detail: "Reveal Island when the pointer reaches the notch.", value: $prefs.hoverEnabled)
                    .disabled(prefs.hoverBounce)
                Divider()
                toggle("Bounce on hover, click to open", detail: "Slightly bounce the notch outward when hovered and wait for a click to expand the full panel.", value: $prefs.hoverBounce)
                Divider()
                row("Global shortcut", detail: "Toggle Island open or closed from anywhere on your Mac.") {
                    Picker("Global shortcut", selection: $prefs.globalShortcut) {
                        ForEach(GlobalShortcutSpec.allCases, id: \.rawValue) { spec in
                            Text(spec.label).tag(spec.rawValue)
                        }
                    }.labelsHidden().frame(width: 150)
                }
                Divider()
                toggle("Small hover preview", detail: "Hover for playback, volume, and sound output. Hover over expand for the full panel.", value: $prefs.hoverPreview)
                    .disabled(prefs.hoverBounce || !prefs.hoverEnabled)
                Divider()
                toggle("Switch tabs on hover", detail: "Pause over a tab or the preview expand button to open it.", value: $prefs.hoverTabs)
                Divider()
                toggle("Corner controls", detail: "Round buttons beside the panel: sections, pin, mixer, and settings, plus a button at the bottom left. Top-left opens the section gallery.", value: $prefs.cornerControls)
                if prefs.cornerControls {
                    Divider()
                    row("Bottom-left button", detail: "Keep the collapse chevron, or point it at any section.") {
                        Picker("Bottom-left button", selection: $prefs.cornerShortcutTab) {
                            Text("Collapse Island").tag(-1)
                            ForEach(prefs.tabOrder.compactMap { IslandTab(rawValue: $0) }, id: \.rawValue) { tab in
                                Text(tab.title).tag(tab.rawValue)
                            }
                        }.labelsHidden().frame(width: 150)
                    }
                }
                Divider()
                seconds("Opening delay", value: $prefs.openDelay, range: 0...0.6).disabled(prefs.hoverBounce || !prefs.hoverEnabled)
                Divider()
                toggle("Instant closing", detail: "Skip the closing delay and animation. Pinned panels stay open.", value: $prefs.instantClose)
                Divider()
                seconds("Closing delay", value: $prefs.closeDelay, range: 0...2).disabled(prefs.instantClose)
            }
            card("STARTUP") {
                toggle("Open at login", detail: "Starts Island when you log in. Added as a login item for this Mac; System Settings → General → Login Items can remove it too.", value: $prefs.launchAtLogin)
                if prefs.launchAtLogin && !LoginItem.isEnabled {
                    Text("The login item could not be written. Island still opens when you launch it.").font(.system(size: 10)).foregroundStyle(.orange)
                }
                Divider()
                toggle("Show icon in menu bar", detail: "Keep the Island icon visible in the macOS status bar.", value: $prefs.showMenuBarIcon)
            }
            card("ACTIVITY CARDS") {
                toggle("Brief activity cards", detail: "Charging when Island HUDs are off, sound output changes, completed focus sessions, and meetings. Cards dismiss after four seconds; hover to keep one visible.", value: $prefs.activityCards)
                Button("Preview activity card") { model.emitActivity(ActivityCard(kind: .power, title: "Power connected", detail: "Example activity card")) }
                    .buttonStyle(.plain).foregroundStyle(prefs.color).disabled(!prefs.activityCards)
            }
            card("A LITTLE TIP") {
                info("pin.fill", "Keep Island open", "Pin the panel while you work. Use Escape or the chevron to collapse it.")
            }
        }
    }
    /// The pane answers "why is it not working" without a log viewer: what each moving part is
    /// doing right now, and one button that turns all of it into text someone else can read.
    var diagnosticsSettings: some View {
        let tap = Diagnostics.shared.tap
        let hud = Diagnostics.shared.hud
        return VStack(alignment: .leading, spacing: 18) {
            card("MEDIA KEYS") {
                row("Key tap", detail: DiagnosticsRules.tapDetail(tap, now: diagnosticsAt)) {
                    statusPill(DiagnosticsRules.tapStatus(tap), tone: tapTone(tap))
                }
                Divider()
                row("Accessibility", detail: accessibilityTrusted
                    ? "Island can read a volume or brightness key. macOS can withdraw this after a rebuild; the row turns amber if it does."
                    : "Without this, Island never sees the key. The change takes effect the next time a key is pressed.") {
                    statusPill(accessibilityTrusted ? "Granted" : "Not granted", tone: accessibilityTrusted ? .green : .orange)
                    Button(accessibilityTrusted ? "Open Settings" : "Grant access") {
                        if accessibilityTrusted { openPrivacyPane("Privacy_Accessibility") } else { requestAccessibility() }
                    }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                }
                Divider()
                row("Interruptions", detail: "macOS switches an event tap off when a callback stalls, on lock, and on some input. Island puts it back; this counts how often.") {
                    Text(DiagnosticsRules.interruptions(tap.revivals)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(tap.revivals == 0 ? .secondary : .primary)
                }
            }
            card("LAST OVERLAY") {
                row("Overlay", detail: DiagnosticsRules.hudDetail(hud, now: diagnosticsAt)) {
                    Text(DiagnosticsRules.hudStatus(hud)).font(.system(size: 11, weight: .medium))
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 190, alignment: .trailing)
                }
                Divider()
                info("rectangle.topthird.inset.filled", "Drawn over every app",
                     "The overlay is a borderless window above the menu bar, so a full-screen app should not hide it. If a key does nothing, the tap row above says which half is failing.")
            }
            card("THIS MAC") {
                row("macOS", detail: "") {
                    Text(diagnosticsSnapshot().system).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                }
                Divider()
                row("Display Island uses", detail: prefs.screenID == "auto"
                    ? "Automatic: the built-in screen, or the first one with a notch."
                    : "Chosen by hand under Appearance.") {
                    Text(diagnosticsSnapshot().display).font(.system(size: 11)).monospacedDigit()
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 250, alignment: .trailing).foregroundStyle(.secondary)
                }
                Divider()
                row("Clipboard history", detail: "Local only, and off until you ask for it.") {
                    statusPill(prefs.clipboardHistory ? "On" : "Off", tone: prefs.clipboardHistory ? .green : .secondary)
                }
                Divider()
                row("Downloads", detail: "Reads the browser's part-files to know what is still arriving.") {
                    Text(model.downloads.isEmpty ? "Idle" : "\(model.downloads.count) in progress")
                        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            card("COPY A REPORT") {
                info("doc.on.doc", "One paste, no screenshots",
                     "Copies the lines above as plain text: the build, the tap, the last overlay and this Mac. Nothing is sent anywhere.")
                Button {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(DiagnosticsRules.report(diagnosticsSnapshot()), forType: .string)
                    copiedAt = Date()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: copiedRecently ? "checkmark.circle.fill" : "doc.on.doc")
                        Text(copiedRecently ? "Copied" : "Copy diagnostics")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(copiedRecently ? .green : prefs.color)
                }.buttonStyle(.plain)
            }
        }
        .onReceive(trustTicker) { _ in
            diagnosticsAt = Date()
            let trusted = AXIsProcessTrusted()
            if trusted != accessibilityTrusted { accessibilityTrusted = trusted }
        }
    }

    var copiedRecently: Bool {
        guard let copiedAt else { return false }
        return Date().timeIntervalSince(copiedAt) < 2.2
    }

    func tapTone(_ tap: TapDiagnosis) -> Color {
        if !tap.configured { return .secondary }
        if !tap.trusted { return .orange }
        return tap.enabled && tap.running ? .green : .orange
    }

    func statusPill(_ text: String, tone: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(tone).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(tone.opacity(0.13), in: Capsule())
        .overlay(Capsule().stroke(tone.opacity(0.22)))
    }

    /// Reads the same screen the panel does, so a report cannot describe a monitor the island is
    /// not on.
    func diagnosticsSnapshot() -> DiagnosticsSnapshot {
        let screen = NSScreen.screens.first(where: { AppDelegate.id($0) == prefs.screenID })
            ?? NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
        let resolution = screen.map { "\(Int($0.frame.width)) × \(Int($0.frame.height)) at \(Int($0.backingScaleFactor))×" } ?? "no display"
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var services = ["Clipboard history: \(prefs.clipboardHistory ? "on" : "off")"]
        services.append("Downloads: \(model.downloads.isEmpty ? "idle" : "\(model.downloads.count) in progress")")
        services.append("Bluetooth overlays: \(prefs.systemHUD ? "on" : "off")")
        return DiagnosticsSnapshot(identity: AppInfo.identity,
                                   system: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
                                   display: "\(screen?.localizedName ?? "Unknown") — \(resolution)",
                                   screenPreference: prefs.screenID == "auto" ? "automatic" : "picked in Appearance",
                                   tap: Diagnostics.shared.tap,
                                   hud: Diagnostics.shared.hud,
                                   services: services,
                                   now: Date())
    }

    var aboutSettings: some View {
        card("THIS BUILD") {
            row("Version", detail: "Version, build and the exact commit this copy was compiled from.") {
                Text(AppInfo.identity).font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Divider()
            toggle("Check for updates", detail: "Asks GitHub once a day whether a newer release exists. The request carries nothing but the app name and version.", value: $prefs.updateCheck)
            Divider()
            row("Updates", detail: updateDetail) {
                switch model.updateStatus {
                case .available(let release):
                    Button("Release notes") { if let url = URL(string: release.pageURL) { NSWorkspace.shared.open(url) } }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                default:
                    Button("Check now") { model.checkForUpdates(force: true) }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                        .disabled(!prefs.updateCheck || model.updateStatus == .checking)
                }
            }
        }
    }
    var updateDetail: String {
        switch model.updateStatus {
        case .idle: return "Not checked yet."
        case .checking: return "Asking GitHub…"
        case .current(let version): return "Up to date. The latest release is \(version)."
        case .available(let release):
            let notes = release.notes.split(separator: "\n").first.map(String.init) ?? ""
            return "\(release.version) is available — \(notes.isEmpty ? "open the release notes to see what changed." : notes)"
        case .failed: return "Could not reach GitHub. It will try again in a day."
        }
    }

    func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 2).fill(prefs.theme.gradient).frame(width: 3, height: 13)
                Text(title).font(.system(size: 9, weight: .semibold)).tracking(1.35).foregroundStyle(.secondary)
                Spacer()
            }.padding(.horizontal, 17).padding(.vertical, 13)
            Rectangle().fill(.white.opacity(0.05)).frame(height: 1)
            VStack(alignment: .leading, spacing: 13, content: content).padding(17)
        }
        .background(.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.white.opacity(0.065)))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
    }
    func row<Content: View>(_ title: String, detail: String = "", @ViewBuilder control: () -> Content) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .medium))
                if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            control()
        }.frame(minHeight: 29)
    }
    func toggle(_ title: String, detail: String, value: Binding<Bool>) -> some View {
        row(title, detail: detail) { Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small) }
    }
    func seconds(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        row(title) {
            Slider(value: value, in: range, step: 0.01).frame(width: 125)
            Text(value.wrappedValue == 0 ? "Instant" : String(format: "%.2fs", value.wrappedValue)).font(.system(size: 10)).monospacedDigit().frame(width: 43)
        }
    }
    func info(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon).foregroundStyle(prefs.color).frame(width: 19).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

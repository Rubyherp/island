import SwiftUI
import AppKit
import Combine

/// The first-run window: four pages that say what Island is, how to open it,
/// which permissions it can use (all optional), and which sections to keep.
/// The same window carries What's New after an update, because it is the same
/// question — "what is this and what changed?" — asked once.
struct OnboardingView: View {
    @ObservedObject var model: IslandState
    @ObservedObject var prefs: Preferences
    let mode: OnboardingPresentation
    let onFinish: () -> Void

    @State private var page = 0
    @State private var trusted = AXIsProcessTrusted()
    private let trustTicker = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private var tint: Color { prefs.color }
    private var isWhatsNew: Bool { mode == .whatsNew }

    var body: some View {
        ZStack {
            Color(red: 0.055, green: 0.059, blue: 0.071)
            RadialGradient(colors: [tint.opacity(0.16), .clear],
                           center: UnitPoint(x: 0.82, y: -0.06), startRadius: 0, endRadius: 460)
            VStack(alignment: .leading, spacing: 0) {
                header
                Divider().overlay(.white.opacity(0.07))
                Group {
                    if isWhatsNew { whatsNew } else { pageContent }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 30)
                .padding(.top, 22)
                footer
            }
        }
        .frame(width: 620, height: 560)
        .environment(\.colorScheme, .dark)
        .tint(tint)
        .onReceive(trustTicker) { _ in trusted = AXIsProcessTrusted() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(.black)
                Image(systemName: "capsule.inset.filled")
                    .font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
            }
            .frame(width: 42, height: 42)
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.12), lineWidth: 1) }
            VStack(alignment: .leading, spacing: 3) {
                Text(isWhatsNew ? "WHAT'S NEW" : "WELCOME")
                    .font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(tint.opacity(0.85))
                Text(isWhatsNew ? "Island \(AppInfo.version)" : OnboardingPlan.title(for: page))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
            }
            Spacer()
            if !isWhatsNew {
                Text("\(page + 1) of \(OnboardingPlan.pageCount)")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 30).padding(.vertical, 20)
    }

    // MARK: Pages

    @ViewBuilder private var pageContent: some View {
        switch page {
        case 0: welcomePage
        case 1: openingPage
        case 2: permissionsPage
        default: sectionsPage
        }
    }

    private var welcomePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            notchPreview
            Text("Island lives in your notch.")
                .font(.system(size: 20, weight: .semibold))
            Text("A quiet strip beside the camera that becomes a panel when you need it: music, per-app volume, clipboard, tasks, downloads, calendar, weather. No account, no telemetry, nothing leaves this Mac.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            bullet("menubar", "It sits in the menu bar too, so the panel is one click away when the pointer is nowhere near the notch.")
            bullet("lock.fill", "Everything is stored locally. Settings → General lists every permission it can use, and each one is optional.")
        }
    }

    private var openingPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Three ways in.").font(.system(size: 20, weight: .semibold))
            hint("cursorarrow.motionlines", "Hover the notch", "A small preview appears with time, battery, music and volume. Keep hovering over its expand button — 0.16s by default — to open the full panel.")
            hint("hand.tap", "Click it", "The compact strip opens the panel outright, and the circles beside it are one press away.")
            hint("square.grid.2x2", "The section gallery", "The top-left circle lists every section in your order, including the ones the strip hides. The bottom-right circle is Settings, where that order lives.")
            Text("Escape, the chevron, or clicking away closes it. Pin keeps it open.")
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 2)
        }
    }

    private var permissionsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Optional, and explained.").font(.system(size: 20, weight: .semibold))
            Text("Island works without all of these. Each adds a feature, and each can be revoked in System Settings at any time.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            permissionRow("accessibility", "Accessibility",
                          detail: "Lets Island replace the volume and brightness keys with its own HUD, and read the player.",
                          state: trusted ? "Granted" : "Not granted",
                          granted: trusted,
                          action: trusted ? "Open Settings" : "Grant access") {
                if trusted { model.openPrivacyPane(PrivacyPane.accessibility) }
                else { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
            }
            permissionRow("music.note", "Automation",
                          detail: "Controls Music and Spotify directly — play, skip, and the queue.",
                          state: "Asked when first used", granted: nil,
                          action: "Open Settings") { model.openPrivacyPane(PrivacyPane.automation) }
            permissionRow("calendar", "Calendar",
                          detail: "Shows the next three events and a countdown in the notch.",
                          state: accessText(model.calendarAccess), granted: model.calendarAccess == .granted,
                          action: model.calendarAccess == .granted ? "Open Settings" : "Allow") {
                if model.calendarAccess == .notDetermined { model.calendar.request() }
                else { model.openPrivacyPane(PrivacyPane.calendars) }
            }
            permissionRow("checklist", "Reminders",
                          detail: "Lists open tasks and completes them in place.",
                          state: accessText(model.reminderAccess), granted: model.reminderAccess == .granted,
                          action: model.reminderAccess == .granted ? "Open Settings" : "Allow") {
                if model.reminderAccess == .notDetermined { model.reminderStore.request() }
                else { model.openPrivacyPane(PrivacyPane.reminders) }
            }
        }
    }

    private var sectionsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which sections do you want in the strip?").font(.system(size: 20, weight: .semibold))
            Text("Every section stays in the gallery either way, and you can change this later in Settings → Layout.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(prefs.tabOrder, id: \.self) { raw in
                        let title = IslandTab(rawValue: raw)?.title ?? "Tab \(raw)"
                        HStack(spacing: 10) {
                            Image(systemName: IslandTab(rawValue: raw)?.icon ?? "questionmark")
                                .font(.system(size: 11)).frame(width: 18).foregroundStyle(tint)
                            Text(title).font(.system(size: 12))
                            Spacer()
                            Toggle(title, isOn: Binding(get: { prefs.visibleTabs.contains(raw) }, set: { on in
                                let tabs = on ? Array(Set(prefs.visibleTabs + [raw])).sorted()
                                              : prefs.visibleTabs.filter { $0 != raw }
                                if !tabs.isEmpty { prefs.visibleTabs = tabs }
                            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                                .disabled(prefs.visibleTabs.count == 1 && prefs.visibleTabs.contains(raw))
                        }
                        .padding(.vertical, 4).padding(.horizontal, 8)
                        .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
            .frame(height: 210)
        }
    }

    // MARK: What's New

    private var whatsNew: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(WhatsNew.notes, id: \.self) { note in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(tint).frame(width: 5, height: 5).padding(.top, 6)
                    Text(.init(note))
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Text("The full list is in CHANGELOG.md.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    // MARK: Pieces

    private var notchPreview: some View {
        HStack {
            Spacer()
            HStack(spacing: 8) {
                Image(systemName: "waveform").font(.system(size: 10, weight: .medium))
                RoundedRectangle(cornerRadius: 3).frame(width: 54, height: 3).opacity(0.5)
                Image(systemName: "battery.75").font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 18).frame(height: 32)
            .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12))
            .overlay {
                UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint).frame(width: 18).padding(.top, 2)
            Text(text).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hint(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(tint).frame(width: 24).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func permissionRow(_ icon: String, _ title: String, detail: String, state: String,
                              granted: Bool?, action: String, perform: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(granted == false ? .gray : tint)
                .frame(width: 24).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 12.5, weight: .semibold))
                    Text(state).font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(granted == true ? tint : .secondary)
                }
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action, action: perform)
                .buttonStyle(.plain).font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                .disabled(granted == true)
                .opacity(granted == true ? 0.55 : 1)
        }
    }

    private func accessText(_ state: AccessState) -> String {
        switch state {
        case .granted: return "Granted"
        case .denied: return "Denied"
        case .notDetermined: return "Not asked"
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if !isWhatsNew {
                HStack(spacing: 6) {
                    ForEach(0..<OnboardingPlan.pageCount, id: \.self) { index in
                        Circle()
                            .fill(index == page ? tint : .white.opacity(0.18))
                            .frame(width: 6, height: 6)
                    }
                }
            }
            Spacer()
            if !isWhatsNew && page > 0 {
                Button("Back") { page = OnboardingPlan.previous(page) }
                    .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Button(isWhatsNew || OnboardingPlan.isLast(page) ? "Done" : "Continue") {
                if isWhatsNew || OnboardingPlan.isLast(page) { onFinish() }
                else { page = OnboardingPlan.next(page) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(tint, in: RoundedRectangle(cornerRadius: 8))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 30).padding(.vertical, 18)
        .background(.black.opacity(0.18))
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.06)).frame(height: 1) }
    }
}

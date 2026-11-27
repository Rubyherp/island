import AppKit
import EventKit
import SwiftUI

extension Color {
    /// EKCalendar colours arrive as NSColor. The core only carries a hex string, so the view
    /// reconstructs the colour without importing EventKit anywhere else.
    init(calendarHex: String) {
        let digits = calendarHex.hasPrefix("#") ? String(calendarHex.dropFirst()) : calendarHex
        var value: UInt64 = 0
        Scanner(string: digits).scanHexInt64(&value)
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

/// Read-only EventKit bridge. It never asks for write access and never mutates the store.
final class CalendarStore: ObservableObject {
    @Published private(set) var events: [CalendarEventSnapshot] = []
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var access: CalendarAccess = .notDetermined
    @Published private(set) var error = ""
    var onChange: (() -> Void)?

    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "local.island.calendar", qos: .utility)
    private var observer: NSObjectProtocol?
    private var refreshing = false
    private var lastRefresh = Date.distantPast

    init() {
        access = AccessRules.state(for: EKEventStore.authorizationStatus(for: .event))
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh(force: true)
        }
        if access == .granted { refresh(force: true) }
    }
    deinit { stop() }


    /// Creates the event a quick-add line described, in the calendar EventKit would use for a
    /// new event. Returns false when there is no writable calendar or the save failed.
    @discardableResult
    func addEvent(_ draft: CalendarDraft) -> Bool {
        guard access == .granted else { return false }
        guard let start = Calendar.current.date(from: draft.start) else { return false }
        guard let calendar = store.defaultCalendarForNewEvents ?? store.calendars(for: .event).first else {
            error = "No calendar to add to."
            onChange?()
            return false
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = draft.title
        event.isAllDay = draft.allDay
        event.startDate = start
        event.endDate = draft.allDay
            ? (draft.end.flatMap { Calendar.current.date(from: $0) }
               ?? Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start)
            : (draft.end.flatMap { Calendar.current.date(from: $0) }
               ?? start.addingTimeInterval(CalendarPlanner.defaultEventMinutes * 60))
        if let repeats = draft.repeats {
            event.addRecurrenceRule(repeats.rule)
        }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            error = ""
            refresh(force: true)
            return true
        } catch {
            self.error = error.localizedDescription
            onChange?()
            return false
        }
    }

    /// The user can change the grant in System Settings while Island is running.
    func refreshAccess() {
        let current = AccessRules.state(for: EKEventStore.authorizationStatus(for: .event))
        guard current != access else { return }
        let revoked = AccessRules.clearsData(from: access, to: current)
        access = current
        if AccessRules.shouldLoad(current) {
            refresh(force: true)
        } else if revoked {
            // Revoking access must also clear the stale countdown and calendar toggles.
            events = []
            calendars = []
        }
        onChange?()
    }

    func request() {
        guard access == .notDetermined else { refreshAccess(); return }
        store.requestFullAccessToEvents { [weak self] granted, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.access = granted ? .granted : .denied
                self.error = error?.localizedDescription ?? ""
                if granted {
                    self.refresh(force: true)
                } else {
                    self.events = []
                    self.calendars = []
                }
                self.onChange?()
            }
        }
    }

    /// EventKit reads happen off the main thread; only the published snapshot returns to it.
    func refresh(force: Bool = false) {
        refreshAccess()
        guard access == .granted, !refreshing, force || Date().timeIntervalSince(lastRefresh) > 20 else { return }
        refreshing = true
        let store = self.store
        queue.async { [weak self] in
            let now = Date()
            let day = Calendar.current.startOfDay(for: now)
            let start = day.addingTimeInterval(-24 * 60 * 60)
            let end = Calendar.current.date(byAdding: .day, value: 4, to: day) ?? now.addingTimeInterval(4 * 86_400)
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            let snapshots = store.events(matching: predicate)
                .filter { !$0.isDetached && $0.status != .canceled }
                .map(Self.snapshot)
                .sorted { lhs, rhs in
                    if lhs.start != rhs.start { return lhs.start < rhs.start }
                    return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
                }
            let calendars = store.calendars(for: .event)
                .map(Self.info)
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshing = false
                self.lastRefresh = Date()
                if self.events != snapshots { self.events = snapshots }
                if self.calendars != calendars { self.calendars = calendars }
                self.onChange?()
            }
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
    }

    private static func snapshot(_ event: EKEvent) -> CalendarEventSnapshot {
        let start = event.startDate ?? Date()
        let identifier = event.eventIdentifier
            ?? "\(event.calendar?.calendarIdentifier ?? "calendar")-\(start.timeIntervalSince1970)-\(event.title ?? "")"
        return CalendarEventSnapshot(
            // Recurring occurrences can share an identifier, so the start instant is part of the key.
            id: "\(identifier)@\(start.timeIntervalSince1970)",
            title: event.title ?? "",
            start: start,
            end: event.endDate ?? start,
            allDay: event.isAllDay,
            location: event.location ?? "",
            calendarName: event.calendar?.title ?? "",
            calendarID: event.calendar?.calendarIdentifier ?? "",
            colorHex: hex(event.calendar?.color),
            url: event.url,
            calendarItemIdentifier: event.calendarItemIdentifier,
            recurring: event.hasRecurrenceRules
        )
    }

    private static func info(_ calendar: EKCalendar) -> CalendarInfo {
        CalendarInfo(id: calendar.calendarIdentifier,
                     title: calendar.title,
                     source: calendar.source.title,
                     colorHex: hex(calendar.color),
                     isBirthday: calendar.type == .birthday)
    }

    private static func hex(_ color: NSColor?) -> String {
        guard let rgb = color?.usingColorSpace(.sRGB) else { return "#8E8E93" }
        return String(format: "#%02X%02X%02X",
                      Int((rgb.redComponent * 255).rounded()),
                      Int((rgb.greenComponent * 255).rounded()),
                      Int((rgb.blueComponent * 255).rounded()))
    }

    static func openCalendar() {
        if let url = URL(string: "ical://") { NSWorkspace.shared.open(url) }
    }

    /// Open the exact occurrence when Calendar accepts its URL; otherwise fall back to Calendar.
    static func openEvent(_ event: CalendarEventSnapshot) {
        if let url = CalendarLinker.url(for: event), NSWorkspace.shared.open(url) { return }
        openCalendar()
    }
}

/// The Calendar tab: one glance at what is next, never a full calendar app in the notch.
struct CalendarTabView: View {
    let access: CalendarAccess
    let events: [CalendarEventSnapshot]
    let hasSelectedCalendars: Bool
    @Binding var scope: CalendarAgendaScope
    let tint: Color
    let onRequest: () -> Void
    let onOpenSettings: () -> Void
    let onOpenCalendar: () -> Void
    let onOpenEvent: (CalendarEventSnapshot) -> Void
    let onJoin: (URL) -> Void
    var onAddEvent: ((String) -> Bool)? = nil
    var onStartFocus: ((CalendarEventSnapshot) -> Void)? = nil
    var onCopyText: ((String, String) -> Void)? = nil

    @State private var adding = false
    @State private var draftText = ""
    @FocusState private var addFocused: Bool

    /// What the field currently means, so the badge and Return agree.
    private var eventDraft: CalendarDraft? {
        CalendarPlanner.draft(from: draftText, now: Date())
    }

    private func submitEvent() {
        guard onAddEvent?(draftText) == true else { return }
        draftText = ""
        withAnimation(.easeOut(duration: 0.16)) { adding = false }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let filtered = CalendarPlanner.events(for: scope, in: events, now: context.date)
                    let running = filtered.first?.isRunning(at: context.date) == true
                    let headerText: String = {
                        if running { return "NOW" }
                        switch scope {
                        case .upcoming: return "UP NEXT"
                        case .today: return "TODAY · \(filtered.count)"
                        case .tomorrow: return "TOMORROW · \(filtered.count)"
                        }
                    }()
                    Text(headerText)
                        .font(.system(size: 8, weight: .semibold)).tracking(1.8).foregroundStyle(.gray)
                }
                if access == .granted, hasSelectedCalendars {
                    HStack(spacing: 3) {
                        ForEach(CalendarAgendaScope.allCases, id: \.rawValue) { item in
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                    scope = item
                                }
                            } label: {
                                Text(item.title)
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .frame(height: 18)
                                    .foregroundStyle(scope == item ? .white : .white.opacity(0.65))
                                    .background(scope == item ? tint.opacity(0.32) : .white.opacity(0.04), in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(1.5)
                    .background(.white.opacity(0.05), in: Capsule())
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    let filtered = CalendarPlanner.events(for: scope, in: events, now: context.date)
                    if let joinable = filtered.first(where: { CalendarPlanner.isJoinable($0, now: context.date) && CalendarPlanner.meetingURL(for: $0) != nil }),
                       let url = CalendarPlanner.meetingURL(for: joinable) {
                        Button {
                            onJoin(url)
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "video.fill").font(.system(size: 7.5))
                                Text("Join Now")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .fixedSize()
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .frame(height: 17)
                            .background(CalendarPlanner.isSoon(joinable, now: context.date, within: 5 * 60) ? Color.orange : tint, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Join \(joinable.displayTitle)")
                    }
                }
                if onAddEvent != nil, access == .granted, hasSelectedCalendars {
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) { adding.toggle() }
                        if !adding { draftText = "" }
                    } label: {
                        Image(systemName: adding ? "xmark" : "plus")
                            .font(.system(size: 9.5, weight: .semibold))
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(adding ? .gray : tint)
                    .help(adding ? "Cancel new event" : "New event")
                    .accessibilityLabel(adding ? "Cancel new event" : "New event")
                }
                Button(action: onOpenCalendar) {
                    HStack(spacing: 3) {
                        Text("Open Calendar")
                        Image(systemName: "arrow.up.right").font(.system(size: 7))
                    }.font(.system(size: 9, weight: .medium)).foregroundStyle(tint)
                }.buttonStyle(.plain).help("Open Calendar").accessibilityLabel("Open Calendar")
            }.frame(height: 20)
            if adding {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                    TextField("Lunch friday 12pm", text: $draftText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5))
                        .focused($addFocused)
                        .onSubmit(submitEvent)
                        .accessibilityLabel("New event")
                    if let draft = eventDraft {
                        Text(CalendarPlanner.draftLabel(draft, now: Date()))
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(tint)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 5)
                            .frame(height: 14)
                            .background(tint.opacity(0.16), in: Capsule())
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                .onAppear {
                    // Focus has to be asked for after the field joins the window, or the
                    // caret never lands in it and the row reads as a label.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { addFocused = true }
                }
                .transition(.opacity)
            }
            Group {
                switch access {
                case .granted:
                    grantedBody
                case .notDetermined:
                    permissionBody(title: "Your next meeting, at a glance.",
                                   detail: "Island reads your calendar to show what is next. It never creates or edits events.",
                                   button: "Connect Calendar", action: onRequest)
                case .denied:
                    permissionBody(title: "Calendar access is off.",
                                   detail: "Allow Island under Privacy & Security → Calendars.",
                                   button: "Open Settings", action: onOpenSettings)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var grantedBody: some View {
        if !hasSelectedCalendars {
            emptyState("No calendars selected.", "Turn one on in Settings → Calendar.")
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let filtered = CalendarPlanner.events(for: scope, in: events, now: context.date)
                if filtered.isEmpty {
                    emptyState(scope == .tomorrow ? "Nothing scheduled tomorrow." : "Nothing left today.",
                               scope == .tomorrow ? "Switch to Next to see later events." : "The next event appears here and beside the notch.")
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 3) {
                            ForEach(filtered) { event in
                                CalendarEventRow(event: event, now: context.date, tint: tint,
                                                 onOpenEvent: onOpenEvent, onJoin: onJoin,
                                                 onStartFocus: onStartFocus, onCopyText: onCopyText)
                            }
                        }
                        .padding(.trailing, 2)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .contentShape(Rectangle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func emptyState(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 12, weight: .medium))
            Text(detail).font(.system(size: 9)).foregroundStyle(.gray)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func permissionBody(title: String, detail: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.clock").font(.system(size: 24)).foregroundStyle(tint).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 9)).foregroundStyle(.gray).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button(button, action: action)
                .buttonStyle(.plain).font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 25)
                .background(tint.opacity(0.16), in: Capsule()).foregroundStyle(tint)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CalendarEventRow: View {
    let event: CalendarEventSnapshot
    let now: Date
    let tint: Color
    let onOpenEvent: (CalendarEventSnapshot) -> Void
    let onJoin: (URL) -> Void
    var onStartFocus: ((CalendarEventSnapshot) -> Void)? = nil
    var onCopyText: ((String, String) -> Void)? = nil

    private var meetingLink: URL? {
        CalendarPlanner.meetingURL(for: event)
    }

    private var joinURL: URL? {
        guard CalendarPlanner.isJoinable(event, now: now) else { return nil }
        return meetingLink
    }

    private var focusMinutes: Int {
        CalendarPlanner.focusMinutes(for: event, now: now)
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if let url = joinURL { onJoin(url) } else { onOpenEvent(event) }
            } label: {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color(calendarHex: event.colorHex))
                        .frame(width: 3, height: 24)
                    Group {
                        if event.allDay { Text("All day") }
                        else { Text(event.start, format: .dateTime.hour().minute()) }
                    }
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(event.isRunning(at: now) ? tint : .white.opacity(0.8))
                    .frame(width: 56, alignment: .leading).lineLimit(1).minimumScaleFactor(0.75)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.displayTitle).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        Text(CalendarPlanner.detail(for: event, now: now)).font(.system(size: 8.5))
                            .foregroundStyle(.gray).lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if joinURL != nil {
                        let urgent = CalendarPlanner.isSoon(event, now: now, within: 5 * 60) || event.isRunning(at: now)
                        HStack(spacing: 3) {
                            Image(systemName: "video.fill").font(.system(size: 7))
                            Text("Join").font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(urgent ? .black : tint)
                        .padding(.horizontal, 7)
                        .frame(height: 17)
                        .background(urgent ? tint : tint.opacity(0.16), in: Capsule())
                    } else if !event.allDay {
                        Text(CalendarPlanner.relativeLabel(for: event, now: now))
                            .font(.system(size: 9, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(CalendarPlanner.isSoon(event, now: now) ? tint : .gray)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(joinURL == nil ? "Open event in Calendar" : "Join meeting")
            .accessibilityLabel(joinURL == nil
                                ? "\(event.displayTitle), \(CalendarPlanner.relativeLabel(for: event, now: now))"
                                : "Join \(event.displayTitle)")

            if let onStartFocus, !event.allDay {
                Button {
                    onStartFocus(event)
                } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.gray)
                        .frame(width: 16, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Start \(focusMinutes)m Focus block for \(event.displayTitle)")
                .accessibilityLabel("Start Focus for \(event.displayTitle)")
            }
        }
        .padding(.horizontal, 7).frame(height: 27)
        .background(.white.opacity(event.isRunning(at: now) ? 0.075 : 0.045),
                    in: RoundedRectangle(cornerRadius: 7))
        .overlay(alignment: .bottomLeading) {
            if let progress = CalendarPlanner.runningProgress(for: event, now: now) {
                GeometryReader { geo in
                    Capsule()
                        .fill(tint.opacity(0.75))
                        .frame(width: max(6, geo.size.width * progress), height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
        .contextMenu {
            if let url = meetingLink {
                Button("Join Meeting") { onJoin(url) }
                if let onCopyText {
                    Button("Copy Meeting Link") {
                        onCopyText(url.absoluteString, "Copied meeting link")
                    }
                }
            }
            if let onStartFocus {
                Button("Start Focus Block (\(focusMinutes)m)") {
                    onStartFocus(event)
                }
            }
            if let onCopyText {
                Button("Copy Event Summary") {
                    onCopyText(CalendarPlanner.summaryText(for: event), "Copied event summary")
                }
            }
            Divider()
            Button("Open in Calendar") { onOpenEvent(event) }
        }
    }
}

/// EventKit speaks in rules; the parser speaks in days. One conversion, in the one file that
/// already owns the store, so `Core.swift` stays free of EventKit and stays testable.
extension ReminderPlanner.Repeat {
    var rule: EKRecurrenceRule {
        switch self {
        case .daily(let every):
            return EKRecurrenceRule(recurrenceWith: .daily, interval: every, end: nil)
        case .weekly(let every, let weekdays):
            let days = weekdays.compactMap { EKWeekday(rawValue: $0) }
                .map { EKRecurrenceDayOfWeek($0) }
            // Weekly is the one frequency that names its days, so it needs the long initialiser.
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: every,
                                    daysOfTheWeek: days.isEmpty ? nil : days,
                                    daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil,
                                    daysOfTheYear: nil, setPositions: nil, end: nil)
        case .monthly(let every):
            return EKRecurrenceRule(recurrenceWith: .monthly, interval: every, end: nil)
        }
    }
}

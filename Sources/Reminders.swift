import AppKit
import EventKit
import SwiftUI

/// Read/write EventKit bridge for Reminders. The only mutation is completing a reminder the user
/// ticked in the notch; titles, dates and lists are never edited.
final class ReminderStore: ObservableObject {
    @Published private(set) var reminders: [ReminderSnapshot] = []
    @Published private(set) var access: ReminderAccess = .notDetermined
    @Published private(set) var error = ""
    var onChange: (() -> Void)?

    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "local.island.reminders", qos: .utility)
    private var observer: NSObjectProtocol?
    private var objects: [String: EKReminder] = [:]
    private var refreshing = false
    private var lastRefresh = Date.distantPast

    init() {
        access = AccessRules.state(for: EKEventStore.authorizationStatus(for: .reminder))
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh(force: true)
        }
        if access == .granted {
            #if !ISLAND_LAYOUT_TESTS
            refresh(force: true)
            #endif
        }
    }
    deinit { stop() }


    func refreshAccess() {
        let current = AccessRules.state(for: EKEventStore.authorizationStatus(for: .reminder))
        guard current != access else { return }
        let revoked = AccessRules.clearsData(from: access, to: current)
        access = current
        if AccessRules.shouldLoad(current) {
            refresh(force: true)
        } else if revoked {
            reminders = []
            objects = [:]
        }
        onChange?()
    }

    func request() {
        guard access == .notDetermined else { refreshAccess(); return }
        store.requestFullAccessToReminders { [weak self] granted, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.access = granted ? .granted : .denied
                self.error = error?.localizedDescription ?? ""
                if granted { self.refresh(force: true) } else { self.reminders = []; self.objects = [:] }
                self.onChange?()
            }
        }
    }

    func refresh(force: Bool = false) {
        refreshAccess()
        guard access == .granted, !refreshing, force || Date().timeIntervalSince(lastRefresh) > 20 else { return }
        refreshing = true
        let store = self.store
        queue.async { [weak self] in
            let predicate = store.predicateForReminders(in: nil)
            store.fetchReminders(matching: predicate) { [weak self] fetched in
                let all = (fetched ?? []).compactMap { $0 }.filter { !$0.isCompleted }
                let snapshots = all.map(Self.snapshot)
                var objects: [String: EKReminder] = [:]
                for reminder in all { objects[Self.identifier(reminder)] = reminder }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.refreshing = false
                    self.lastRefresh = Date()
                    self.error = ""
                    if self.reminders != snapshots { self.reminders = snapshots }
                    self.objects = objects
                    self.onChange?()
                }
            }
        }
    }

    /// Returns false when the reminder disappeared or EventKit could not save it.
    @discardableResult
    func complete(_ reminder: ReminderSnapshot) -> Bool {
        guard access == .granted else { return false }
        guard let object = objects[reminder.id] else {
            refresh(force: true)
            return false
        }
        object.isCompleted = true
        object.completionDate = Date()
        do {
            try store.save(object, commit: true)
            objects.removeValue(forKey: reminder.id)
            reminders.removeAll { $0.id == reminder.id }
            error = ""
            onChange?()
            return true
        } catch {
            self.error = error.localizedDescription
            onChange?()
            return false
        }
    }

    /// Takes a tick back. Completing drops the object from `objects`, so this asks
    /// EventKit for it again by `calendarItemIdentifier` rather than trusting a cache
    /// that has already forgotten it.
    @discardableResult
    func uncomplete(_ id: String) -> Bool {
        guard access == .granted else { return false }
        guard let object = store.calendarItem(withIdentifier: id) as? EKReminder else {
            error = "That reminder is no longer in Reminders."
            onChange?()
            return false
        }
        object.isCompleted = false
        object.completionDate = nil
        do {
            try store.save(object, commit: true)
            error = ""
            refresh(force: true)
            return true
        } catch {
            self.error = error.localizedDescription
            onChange?()
            return false
        }
    }

    /// Pushes a task to a new due date, or clears it. Like undo, this re-fetches the object by
    /// identifier: the row was drawn from a snapshot, and a refresh may have replaced it since.
    @discardableResult
    func reschedule(_ id: String, to due: DateComponents?) -> Bool {
        guard access == .granted else { return false }
        guard let object = store.calendarItem(withIdentifier: id) as? EKReminder else {
            error = "That reminder is no longer in Reminders."
            onChange?()
            return false
        }
        object.dueDateComponents = due
        do {
            try store.save(object, commit: true)
            error = ""
            refresh(force: true)
            return true
        } catch {
            self.error = error.localizedDescription
            onChange?()
            return false
        }
    }

    /// Creates a new incomplete reminder in the user's default Reminders list.
    /// A date the user typed reaches EventKit as `dueDateComponents`; a day without a
    /// time leaves `hour` unset so the row says "Tomorrow" rather than midnight.
    @discardableResult
    func add(_ rawTitle: String, due: DateComponents? = nil,
             repeats: ReminderPlanner.Repeat? = nil) -> Bool {
        guard access == .granted, let title = ReminderPlanner.normalizedTitle(rawTitle) else { return false }
        guard let calendar = store.defaultCalendarForNewReminders() ?? store.calendars(for: .reminder).first else {
            error = "No Reminders list available."
            onChange?()
            return false
        }
        let item = EKReminder(eventStore: store)
        item.calendar = calendar
        item.title = title
        item.dueDateComponents = due
        if let repeats {
            item.addRecurrenceRule(repeats.rule)
        }
        do {
            try store.save(item, commit: true)
            let snap = Self.snapshot(item)
            objects[snap.id] = item
            reminders.insert(snap, at: 0)
            error = ""
            onChange?()
            return true
        } catch {
            self.error = error.localizedDescription
            onChange?()
            return false
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
    }

    static func openReminders() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app"))
        }
    }

    private static func identifier(_ reminder: EKReminder) -> String {
        reminder.calendarItemIdentifier
    }

    private static func snapshot(_ reminder: EKReminder) -> ReminderSnapshot {
        let components = reminder.dueDateComponents
        let due = components.flatMap { Calendar.current.date(from: $0) }
        return ReminderSnapshot(
            id: identifier(reminder),
            title: reminder.title ?? "",
            due: due,
            hasTime: components?.hour != nil || components?.minute != nil,
            listName: reminder.calendar?.title ?? "",
            listID: reminder.calendar?.calendarIdentifier ?? "",
            completed: reminder.isCompleted,
            priority: reminder.priority)
    }
}

/// What the header pill needs to say and what it needs to undo, captured when the tick
/// happened so a background refresh cannot change the title under the user's finger.
struct UndoPill: Equatable {
    let id: String
    let label: String
}

struct RemindersTabView: View {
    let access: ReminderAccess
    let reminders: [ReminderSnapshot]
    let error: String
    let tint: Color
    let onRequest: () -> Void
    let onOpenSettings: () -> Void
    let onOpenReminders: () -> Void
    let onComplete: (ReminderSnapshot) -> Bool
    var onUndo: ((String) -> Void)? = nil
    var onSnooze: ((ReminderSnapshot, ReminderPlanner.Snooze?) -> Void)? = nil
    var onHold: ((Bool) -> Void)? = nil
    var onAdd: ((String, DateComponents?, ReminderPlanner.Repeat?) -> Bool)? = nil
    var activeFocusTaskID: String? = nil
    var onStartFocus: ((ReminderSnapshot) -> Void)? = nil
    var onFocusInput: (() -> Void)? = nil
    var focusRevision: Int = 0

    @State private var draftTitle = ""
    @State private var undoTarget: UndoPill?
    @State private var undoToken = 0
    @State private var filter: ReminderPlanner.Filter = .all
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let overdue = ReminderPlanner.overdueCount(reminders, now: context.date)
                    let dueCount = ReminderPlanner.todayCount(reminders, now: context.date) + overdue
                    let lists = ReminderPlanner.availableLists(reminders, limit: 2)
                    HStack(spacing: 5) {
                        Text(ReminderPlanner.headerLabel(reminders, now: context.date))
                            .font(.system(size: 8, weight: .semibold)).tracking(1.6)
                            .foregroundStyle(overdue > 0 ? .orange : .gray)
                            .fixedSize()
                        if undoTarget == nil, access == .granted, reminders.count > 1, (dueCount > 0 || !lists.isEmpty) {
                            filterPill(title: "All", active: filter == .all) { filter = .all }
                            if dueCount > 0 || filter == .due {
                                filterPill(title: "Due (\(dueCount))", active: filter == .due) { filter = .due }
                            }
                            ForEach(lists, id: \.self) { listName in
                                filterPill(title: listName, active: filter == .list(listName)) {
                                    filter = filter == .list(listName) ? .all : .list(listName)
                                }
                            }
                        }
                    }
                }
                if let undoTarget { undoPill(undoTarget) }
                Spacer(minLength: 2)
                if reminders.count > 3 {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.gray.opacity(0.75))
                        .help("Scroll for more tasks")
                        .accessibilityLabel("Scroll for more tasks")
                }
                Button(action: onOpenReminders) {
                    HStack(spacing: 3) {
                        Text("Open Reminders")
                        Image(systemName: "arrow.up.right").font(.system(size: 7))
                    }.font(.system(size: 9, weight: .medium)).foregroundStyle(tint).fixedSize()
                }.buttonStyle(.plain).help("Open Reminders").accessibilityLabel("Open Reminders")
            }.frame(height: 14)

            if access == .granted, onAdd != nil {
                quickAddBar
            }

            Group {
                switch access {
                case .granted:
                    grantedBody
                case .notDetermined:
                    permissionBody(title: "Your reminders, at a glance.",
                                   detail: "Island shows incomplete reminders and lets you tick them off or add new ones.",
                                   button: "Connect Reminders", action: onRequest)
                case .denied:
                    permissionBody(title: "Reminders access is off.",
                                   detail: "Allow Island under Privacy & Security → Reminders.",
                                   button: "Open Settings", action: onOpenSettings)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func filterPill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 7.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? .black : .gray)
                .lineLimit(1)
                .frame(maxWidth: 72)
                .padding(.horizontal, 5)
                .frame(height: 13)
                .background(active ? tint : Color.white.opacity(0.06), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var quickAddBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            TextField("New reminder…", text: $draftTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 10.5))
                .focused($inputFocused)
                .onSubmit(submitDraft)
                .simultaneousGesture(TapGesture().onEnded { onFocusInput?() })
                .accessibilityLabel("New reminder")
            if let draft = parsedDraft, let label = ReminderPlanner.draftLabel(draft, now: Date()) {
                Text(label)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .frame(height: 14)
                    .background(tint.opacity(0.16), in: Capsule())
                    .help("Due \(label)")
                    .accessibilityLabel("Due \(label)")
                    .transition(.opacity)
            }
            if parsedDraft != nil {
                Button("Add", action: submitDraft)
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        .onChange(of: focusRevision) { _, _ in
            inputFocused = true
        }
    }

    /// What the field currently means, so the badge and the Add button agree with what
    /// Return will do.
    private var parsedDraft: ReminderPlanner.Draft? {
        ReminderPlanner.parseDraft(draftTitle, now: Date())
    }

    private func submitDraft() {
        guard let draft = ReminderPlanner.parseDraft(draftTitle, now: Date()) else { return }
        if onAdd?(draft.title, draft.due, draft.repeats) == true {
            draftTitle = ""
        }
    }

    /// The tick is the only destructive-feeling action in the tab, so the row's own
    /// completion goes through here: a saved tick offers Undo for five seconds, and a
    /// tick EventKit refused offers nothing rather than a button that cannot work.
    private func complete(_ reminder: ReminderSnapshot) {
        guard onComplete(reminder) else { return }
        guard onUndo != nil else { return }
        undoToken += 1
        let token = undoToken
        withAnimation(.easeOut(duration: 0.16)) {
            undoTarget = UndoPill(id: reminder.id, label: ReminderPlanner.undoTitle(reminder.displayTitle))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            guard undoToken == token else { return }
            withAnimation(.easeOut(duration: 0.16)) { undoTarget = nil }
        }
    }

    private func undoPill(_ target: UndoPill) -> some View {
        Button {
            onUndo?(target.id)
            withAnimation(.easeOut(duration: 0.16)) { undoTarget = nil }
        } label: {
            HStack(spacing: 4) {
                Text("Completed “\(target.label)”")
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                Text("·").foregroundStyle(.gray.opacity(0.7))
                Text("Undo").foregroundStyle(tint)
            }
            .font(.system(size: 8.5, weight: .semibold))
            .padding(.horizontal, 6)
            .frame(height: 14)
            .background(.white.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Undo completing “\(target.label)”")
        .accessibilityLabel("Undo completing \(target.label)")
        .transition(.opacity)
    }

    @ViewBuilder private var grantedBody: some View {
        if reminders.isEmpty {
            emptyState(error.isEmpty ? "All clear." : "Couldn’t read reminders.",
                       error.isEmpty ? "Nothing incomplete right now." : error)
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let filtered = ReminderPlanner.filtered(reminders, by: filter, now: context.date)
                let visible = ReminderPlanner.upcoming(filtered, now: context.date, limit: max(1, filtered.count))
                if visible.isEmpty {
                    VStack(spacing: 4) {
                        Text("No matching tasks.")
                            .font(.system(size: 11, weight: .medium))
                        Button("Show All Tasks") { filter = .all }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 3) {
                            ForEach(visible) { reminder in
                                ReminderRow(reminder: reminder, now: context.date, tint: tint,
                                            isFocusedTask: activeFocusTaskID == reminder.id,
                                            onOpen: onOpenReminders, onComplete: complete,
                                            onStartFocus: onStartFocus,
                                            onSnooze: onSnooze, onHold: onHold)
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
            Text(detail).font(.system(size: 9)).foregroundStyle(.gray).lineLimit(2)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func permissionBody(title: String, detail: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checklist").font(.system(size: 24)).foregroundStyle(tint).frame(width: 34)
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

struct ReminderRow: View {
    let reminder: ReminderSnapshot
    let now: Date
    let tint: Color
    var isFocusedTask: Bool = false
    let onOpen: () -> Void
    let onComplete: (ReminderSnapshot) -> Void
    var onStartFocus: ((ReminderSnapshot) -> Void)? = nil
    var onSnooze: ((ReminderSnapshot, ReminderPlanner.Snooze?) -> Void)? = nil
    var onHold: ((Bool) -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Button { onComplete(reminder) } label: {
                Image(systemName: "circle").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint).frame(width: 22, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .help("Mark \(reminder.displayTitle) complete")
                .accessibilityLabel("Complete \(reminder.displayTitle)")

            Button(action: onOpen) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            if let badge = reminder.priorityBadge {
                                Text(badge)
                                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(reminder.isHighPriority ? .orange : tint)
                            }
                            Text(reminder.displayTitle).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        }
                        HStack(spacing: 5) {
                            Text(ReminderPlanner.dueLabel(for: reminder, now: now))
                                .foregroundStyle(ReminderPlanner.dueLabel(for: reminder, now: now) == "Overdue" ? .orange : .gray)
                            if !reminder.listName.isEmpty {
                                Text("·").foregroundStyle(.gray)
                                Text(reminder.listName).foregroundStyle(.gray).lineLimit(1)
                            }
                        }.font(.system(size: 8.5))
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "arrow.up.right").font(.system(size: 8)).foregroundStyle(.gray)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .help("Open \(reminder.displayTitle) in Reminders")
                .accessibilityLabel("\(reminder.displayTitle), \(ReminderPlanner.dueLabel(for: reminder, now: now))")

            if let onStartFocus {
                Button {
                    onStartFocus(reminder)
                } label: {
                    Image(systemName: isFocusedTask ? "timer.circle.fill" : "timer")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isFocusedTask ? tint : .gray)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isFocusedTask ? "Active Focus task · Click to open Focus timer" : "Start Focus session on “\(reminder.displayTitle)”")
                .accessibilityLabel("Start Focus on \(reminder.displayTitle)")
            }

            if let onSnooze {
                ReminderSnoozeButton(reminder: reminder, now: now,
                                     onPick: { onSnooze(reminder, $0) },
                                     hold: { onHold?($0) })
                    .frame(width: 16, height: 18)
            }
        }
        .padding(.horizontal, 7).frame(height: 27)
        .background(isFocusedTask ? tint.opacity(0.11) : .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
        .contextMenu {
            if let onStartFocus {
                Button("Start Focus Session") { onStartFocus(reminder) }
            }
            Button("Mark Complete") { onComplete(reminder) }
            Button("Copy Title") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(reminder.displayTitle, forType: .string)
            }
            Divider()
            Button("Open in Reminders") { onOpen() }
        }
    }
}

/// The reschedule control. A native `NSMenu` for the same reason the output picker is one:
/// menu tracking keeps the panel open, where a SwiftUI menu in a re-sized panel drops it.
struct ReminderSnoozeButton: NSViewRepresentable {
    let reminder: ReminderSnapshot
    let now: Date
    let onPick: (ReminderPlanner.Snooze?) -> Void
    let hold: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(reminder: reminder, now: now, onPick: onPick, hold: hold)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.open(_:)))
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9.5, weight: .semibold))
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.reminder = reminder
        context.coordinator.now = now
        context.coordinator.onPick = onPick
        context.coordinator.hold = hold
        button.toolTip = "Reschedule \(reminder.displayTitle)"
        button.setAccessibilityLabel("Reschedule \(reminder.displayTitle)")
    }

    final class Coordinator: NSObject {
        var reminder: ReminderSnapshot
        var now: Date
        var onPick: (ReminderPlanner.Snooze?) -> Void
        var hold: (Bool) -> Void

        init(reminder: ReminderSnapshot, now: Date,
             onPick: @escaping (ReminderPlanner.Snooze?) -> Void, hold: @escaping (Bool) -> Void) {
            self.reminder = reminder
            self.now = now
            self.onPick = onPick
            self.hold = hold
        }

        @objc func open(_ sender: NSButton) {
            hold(true)
            defer { hold(false) }
            let menu = NSMenu(title: "Reschedule")
            menu.autoenablesItems = false
            let heading = menu.addItem(withTitle: "Push \(reminder.displayTitle)", action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(.separator())
            for choice in ReminderPlanner.Snooze.allCases {
                let item = menu.addItem(withTitle: choice.title(now: now), action: #selector(pick(_:)), keyEquivalent: "")
                item.target = self
                item.tag = choice.rawValue
            }
            if reminder.due != nil {
                menu.addItem(.separator())
                let clear = menu.addItem(withTitle: "Clear date", action: #selector(pick(_:)), keyEquivalent: "")
                clear.target = self
                clear.tag = -1
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
        }

        @objc func pick(_ sender: NSMenuItem) {
            onPick(sender.tag < 0 ? nil : ReminderPlanner.Snooze(rawValue: sender.tag))
        }
    }
}

extension SettingsView {
    var reminderGrantDetail: String {
        switch model.reminderAccess {
        case .granted: return "Granted. Island reads incomplete reminders and can mark one complete."
        case .notDetermined: return "Island has not asked yet. It can read and complete reminders."
        case .denied: return "Off in System Settings → Privacy & Security → Reminders."
        }
    }

    var reminderGrantButton: String {
        switch model.reminderAccess {
        case .granted: return "Refresh"
        case .notDetermined: return "Connect Reminders"
        case .denied: return "Open Settings"
        }
    }

    var reminderSummary: String {
        guard model.reminderAccess == .granted else { return "Connect Reminders to see what's due." }
        if model.reminders.isEmpty { return "Nothing incomplete right now." }
        let count = model.reminders.count
        return "\(count) incomplete reminder\(count == 1 ? "" : "s")."
    }

    var reminderSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            card("REMINDERS ACCESS") {
                row("Access", detail: reminderGrantDetail) {
                    Button(reminderGrantButton) { model.requestReminderAccess() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(prefs.color)
                }
                Divider()
                info("checkmark.circle", "Add or tick one off", "Quickly add a new reminder to your default list or mark an existing one complete. Island never edits or deletes existing reminders.")
            }
            card("WHAT IT READS") {
                info("checklist", "Incomplete reminders", reminderSummary)
                Divider()
                info("hand.raised.fill", "Only when you ask", "Island reads reminders in the background so the tab stays current. No reminder data leaves the Mac.")
            }
            if !model.reminderError.isEmpty {
                Text(model.reminderError).font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

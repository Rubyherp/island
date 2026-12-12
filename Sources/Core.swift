import Foundation
import Darwin
import IOKit
import CoreWLAN

/// What the app calls itself.
///
/// A version alone cannot tell two local builds apart, and "is this the build I think it is?"
/// has been a real question more than once. The build number and the commit make it answerable
/// from anywhere the app shows its name.
enum BuildIdentity {
    /// `1.13.4 (23) · a1b2c3d` — the build and commit are dropped when unknown, so a plain
    /// `swiftc` run of the sources still prints something sensible.
    static func line(version: String, build: String, commit: String) -> String {
        var text = version.isEmpty ? "dev" : version
        let build = build.trimmingCharacters(in: .whitespaces)
        if !build.isEmpty { text += " (\(build))" }
        let commit = commit.trimmingCharacters(in: .whitespaces)
        if !commit.isEmpty, commit != "unknown", commit != "dev" { text += " · \(commit)" }
        return text
    }
}


import CoreGraphics

enum IslandPresentation: Int { case compact, preview, full }

/// Tabs keep stable integer identities because the user's chosen order is persisted. Calendar,
/// Weather and Reminders are appended rather than inserted, so preferences written before they
/// existed still describe the same tabs; only their positions in the default strip are new.
enum IslandTab: Int, CaseIterable {
    // Raw 3 belonged to the retired Space tab. Keep the gap: persisted tab
    // choices reference these numbers, so a later tab must never reuse it.
    case focus = 0, music = 1, shelf = 2, calendar = 4, weather = 5, reminders = 6, mixer = 7, clipboard = 8
    case downloads = 9
    /// Raw 10. "Shots" in the strip because ten tabs leave about 48pt each; the section itself
    /// says "Screenshots".
    case screenshots = 10
    case system = 11

    var title: String {
        switch self {
        case .focus: return "Focus"
        case .music: return "Music"
        case .shelf: return "Shelf"
        case .calendar: return "Calendar"
        case .weather: return "Weather"
        case .reminders: return "Tasks"
        case .mixer: return "Mixer"
        case .clipboard: return "Clipboard"
        case .downloads: return "Downloads"
        case .screenshots: return "Shots"
        case .system: return "System"
        }
    }
    var icon: String {
        switch self {
        case .focus: return "timer"
        case .music: return "waveform"
        case .shelf: return "tray"
        case .calendar: return "calendar"
        case .weather: return "cloud.sun.fill"
        case .reminders: return "checklist"
        case .mixer: return "speaker.wave.2.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .screenshots: return "camera.viewfinder"
        case .system: return "cpu"
        }
    }
    static var all: [Int] { allCases.map(\.rawValue) }
    /// The daily-use tabs sit before the shelf and note, rather than at the far end of the strip.
    static let defaultOrder = [0, 1, 7, 8, 9, 10, 11, 4, 5, 6, 2]
}

/// What the two wings of the collapsed notch show, and why. The order used to exist in
/// three places at once — `compactPrimaryTab`, `compactSecondaryTab`, and four hand-written
/// accessibility labels — and the labels had already drifted: a wing showing the Mixer or a
/// download announced "Open Island". One table per wing, read by both the click and the
/// spoken name, is the only copy of the order. Adding a section is one row here.
enum CompactWings {
    /// Why a wing is showing what it shows.
    enum Signal: Equatable {
        case playing, session, urgentCalendar, calendar, weather, mixer, downloads
    }

    enum Wing {
        case leading, trailing
    }

    /// A wing's decision: the section to open, and the reason (nil when it is the fallback,
    /// i.e. nothing asked for the wing at all).
    struct Pick: Equatable {
        let tab: IslandTab
        let signal: Signal?
    }

    /// The flags a wing is decided from. Every one of them is already filtered by its own
    /// preference upstream (`calendarCompact`, `weatherCompact`, `compactActivity`), so this
    /// type stays a pure decision over booleans.
    struct Context {
        var playing = false
        var session = false
        var awake = false
        var urgentCalendar = false
        var calendar = false
        var weather = false
        var mixer = false
        var downloads = false
        var fallback: IslandTab = .music

        func isSet(_ signal: Signal) -> Bool {
            switch signal {
            case .playing: return playing
            case .session: return session
            case .urgentCalendar: return urgentCalendar
            case .calendar: return calendar
            case .weather: return weather
            case .mixer: return mixer
            case .downloads: return downloads
            }
        }

        mutating func set(_ signal: Signal) {
            switch signal {
            case .playing: playing = true
            case .session: session = true
            case .urgentCalendar: urgentCalendar = true
            case .calendar: calendar = true
            case .weather: weather = true
            case .mixer: mixer = true
            case .downloads: downloads = true
            }
        }
    }

    /// Playing first, then the running session: the leading wing answers "what is on".
    static let leading: [(tab: IslandTab, signal: Signal)] = [(.music, .playing), (.focus, .session)]

    /// A meeting that is about to start outranks everything, then the session, then
    /// playback, then the services that only whisper.
    static let trailing: [(tab: IslandTab, signal: Signal)] = [
        (.calendar, .urgentCalendar),
        (.focus, .session),
        (.music, .playing),
        (.mixer, .mixer),
        (.downloads, .downloads),
    ]

    /// Where a wing points when nothing is asking for it.
    static let idle: [(tab: IslandTab, signal: Signal)] = [(.calendar, .calendar), (.weather, .weather)]

    static func pick(for wing: Wing, in context: Context) -> Pick {
        let rules = wing == .leading ? leading : trailing
        if let match = rules.first(where: { context.isSet($0.signal) }) {
            return Pick(tab: match.tab, signal: match.signal)
        }
        return idlePick(in: context)
    }

    static func idlePick(in context: Context) -> Pick {
        if let match = idle.first(where: { context.isSet($0.signal) }) {
            return Pick(tab: match.tab, signal: match.signal)
        }
        return Pick(tab: context.fallback, signal: nil)
    }

    /// Something is asking for a wing at all. Keep Awake counts even though it has no wing
    /// of its own: the cup beside the notch still needs the room.
    static func showsActivity(_ context: Context) -> Bool {
        context.playing || context.session || context.awake
            || context.calendar || context.weather || context.mixer || context.downloads
    }
}

/// The four round controls that hang beside the expanded panel, one per corner.
/// The geometry lives here, away from the window, so placement and hit testing
/// are asserted by `test.sh` without a display.
enum CornerSlot: Int, CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing
    /// A second control on the trailing edge, under the pin. Appended so the
    /// four original slots keep their raw values.
    case middleTrailing = 4

    /// How a slot sits down the edge it hangs on.
    enum Rung { case top, middle, bottom }

    var isLeading: Bool { self == .topLeading || self == .bottomLeading }
    var rung: Rung {
        switch self {
        case .topLeading, .topTrailing: return .top
        case .middleTrailing: return .middle
        case .bottomLeading, .bottomTrailing: return .bottom
        }
    }
    var isTop: Bool { rung == .top }
}

/// What a corner does. The top-left opens the section gallery; the trailing
/// column opens the mixer; the bottom-left is either collapse or a section the
/// user picked; the rest take over the header buttons they sit beside.
enum CornerAction: Int, CaseIterable {
    case sections, pin, collapse, settings
    /// A shortcut straight to a section, rather than a control over the panel.
    case mixer = 4
    /// The bottom-left circle when the user has pointed it at a section.
    case shortcut = 5

    static func action(for slot: CornerSlot) -> CornerAction {
        action(for: slot, shortcutTab: nil)
    }

    /// The bottom-left circle is the only configurable one: it keeps the
    /// collapse chevron until a real section is chosen for it.
    static func action(for slot: CornerSlot, shortcutTab: Int?) -> CornerAction {
        switch slot {
        case .topLeading: return .sections
        case .topTrailing: return .pin
        case .middleTrailing: return .mixer
        case .bottomTrailing: return .settings
        case .bottomLeading:
            guard let shortcutTab, IslandTab(rawValue: shortcutTab) != nil else { return .collapse }
            return .shortcut
        }
    }

    var title: String {
        switch self {
        case .sections: return "Sections"
        case .pin: return "Pin Island open"
        case .mixer: return "Mixer"
        case .collapse: return "Collapse Island"
        case .settings: return "Settings"
        case .shortcut: return "Shortcut"
        }
    }

    var symbol: String {
        switch self {
        case .sections: return "square.grid.2x2"
        case .pin: return "pin"
        case .mixer: return "slider.vertical.3"
        case .collapse: return "chevron.down"
        case .settings: return "gearshape"
        // Only drawn when the chosen section has no icon of its own.
        case .shortcut: return "bolt"
        }
    }
}

enum CornerLayout {
    static let diameter: CGFloat = 44
    /// Space between a circle and the black shape it hangs beside.
    static let gap: CGFloat = 12
    static let margin: CGFloat = 8
    /// Transparent width the window reserves on each side so a circle can sit
    /// outside the island without being clipped.
    static var gutter: CGFloat { margin + diameter + gap }

    static func stageWidth(islandWidth: CGFloat) -> CGFloat { islandWidth + gutter * 2 }

    static func center(_ slot: CornerSlot, stage: CGSize, topInset: CGFloat) -> CGPoint {
        let islandHeight = stage.height - topInset
        let x = slot.isLeading ? margin + diameter / 2 : stage.width - margin - diameter / 2
        let top = topInset + gap + diameter / 2
        let bottom = topInset + islandHeight - gap - diameter / 2
        // A third circle on the trailing edge splits the run into even gaps
        // rather than clustering under the pin and leaving a hole above Settings.
        let y: CGFloat
        switch slot.rung {
        case .top: y = top
        case .middle: y = (top + bottom) / 2
        case .bottom: y = bottom
        }
        return CGPoint(x: x, y: y)
    }

    static func rect(_ slot: CornerSlot, stage: CGSize, topInset: CGFloat) -> CGRect {
        let point = center(slot, stage: stage, topInset: topInset)
        return CGRect(x: point.x - diameter / 2, y: point.y - diameter / 2,
                      width: diameter, height: diameter)
    }

    static func slot(at point: CGPoint, stage: CGSize, topInset: CGFloat) -> CornerSlot? {
        CornerSlot.allCases.first { rect($0, stage: stage, topInset: topInset).contains(point) }
    }

    /// The black shape inside the stage. Every other pixel is transparent, so a
    /// click outside it and outside every circle reaches the app behind.
    static func islandRect(stage: CGSize, topInset: CGFloat) -> CGRect {
        CGRect(x: gutter, y: 0, width: stage.width - gutter * 2, height: stage.height)
    }

    static func hit(_ point: CGPoint, stage: CGSize, topInset: CGFloat) -> Bool {
        islandRect(stage: stage, topInset: topInset).contains(point)
            || slot(at: point, stage: stage, topInset: topInset) != nil
    }

    /// The section gallery: a four-column grid of square-ish tiles. The panel's
    /// body is shorter than two rows plus a third, so with every section on show
    /// the gallery scrolls; these numbers keep that relationship checkable.
    static let galleryColumns = 4
    static let galleryTileHeight: CGFloat = 90
    static let gallerySpacing: CGFloat = 8
    /// Height the body gives the gallery before it has to scroll.
    static let galleryViewport: CGFloat = 196

    static func galleryRows(tiles: Int) -> Int {
        max(1, (tiles + galleryColumns - 1) / galleryColumns)
    }

    static func galleryHeight(tiles: Int) -> CGFloat {
        let rows = CGFloat(galleryRows(tiles: tiles))
        return rows * galleryTileHeight + (rows - 1) * gallerySpacing
    }

    static func galleryNeedsScrolling(tiles: Int) -> Bool {
        galleryHeight(tiles: tiles) > galleryViewport
    }

    /// The four circles never overlap the island, whatever the panel width.
    static func clear(ofIslandAt stage: CGSize) -> Bool {
        CornerSlot.allCases.allSatisfy { rect($0, stage: stage, topInset: 0).maxX <= gutter
            || rect($0, stage: stage, topInset: 0).minX >= stage.width - gutter }
    }
}

/// Reordering a list by dragging one row onto another. Kept here so the move —
/// including the way a forward move shifts every index in between — is asserted
/// without a window.
enum LayoutOrder {
    /// Puts the item at `from` at `to`, leaving every other item's order intact.
    /// Out-of-range or no-op requests return the list untouched.
    static func move<T>(_ list: [T], from: Int, to: Int) -> [T] {
        guard list.indices.contains(from), list.indices.contains(to), from != to else { return list }
        var copy = list
        let item = copy.remove(at: from)
        copy.insert(item, at: to)
        return copy
    }
}

/// What a wheel does over the panel. Only the music section turns one into the
/// master volume; the mixer turns it into the row under the pointer, so a scroll
/// in the mixer can never move the system volume instead.
enum PanelScroll {
    static func takesVolume(tab: Int) -> Bool { tab == IslandTab.music.rawValue }

    /// What a wheel event does over the mixer: nil when the pointer is between
    /// rows (so the list keeps the scroll) or the event carries no movement.
    static func mixerAdjustment(hovered: String?, precise: Bool,
                                delta: Double) -> (id: String, amount: Double)? {
        guard let hovered else { return nil }
        let amount = mixerStep(precise: precise, delta: delta)
        guard amount != 0 else { return nil }
        return (hovered, amount)
    }

    /// How much a single wheel event moves a row's level. A notched mouse is
    /// coarse, a trackpad is smooth and arrives many times per gesture, so the
    /// trackpad factor is smaller and every event is clamped to 4 points — a
    /// flick should not slam a row from 100 to silence.
    static func mixerStep(precise: Bool, delta: Double) -> Double {
        let raw = precise ? delta * 0.35 : delta * 2
        return min(4, max(-4, raw))
    }
}

/// One file a browser is still writing. Browsers rename the file when the
/// download finishes, so a partial disappearing is the completion signal — there
/// is no API to ask, and no permission to ask it with.
struct DownloadItem: Identifiable, Equatable {
    /// The partial file's path: stable across ticks while the bytes grow.
    let id: String
    let name: String
    let bytes: Int64
    /// Only known when the browser publishes it (Safari's `.download` package
    /// carries the size it expects); Chrome and Firefox leave it to the server.
    let total: Int64?
    /// Bytes per second, smoothed over the last few samples.
    let speed: Double
    let modified: Date
}

/// A download that was watched in flight and landed as a finished file in `~/Downloads`.
struct CompletedDownload: Identifiable, Equatable {
    let id: String
    let url: URL
    let name: String
    let bytes: Int64
    let completedAt: Date
}

/// What a download row says and how it is read, free of the filesystem so the
/// numbers can be asserted without one.
enum DownloadRules {
    static let completedLimit = 8

    static func insertingCompleted(_ item: CompletedDownload, into list: [CompletedDownload],
                                   limit: Int = completedLimit) -> [CompletedDownload] {
        var filtered = list.filter { $0.id != item.id }
        filtered.insert(item, at: 0)
        return Array(filtered.prefix(max(1, limit)))
    }
    /// The suffixes browsers write while a transfer is open. Anything else in
    /// the folder is a finished file and does not belong in the list.
    static let partialSuffixes = [".download", ".crdownload", ".part", ".opdownload", ".partial"]

    static func isPartial(_ name: String) -> Bool {
        let lower = name.lowercased()
        return partialSuffixes.contains { lower.hasSuffix($0) }
    }

    /// The name the file will have when it lands, so the row says
    /// "Install.iso" rather than "Install.iso.crdownload".
    static func displayName(_ file: String) -> String {
        let lower = file.lowercased()
        for suffix in partialSuffixes where lower.hasSuffix(suffix) {
            return String(file.dropLast(suffix.count))
        }
        return file
    }

    /// How far along, when the total is known. A partial with no total is not
    /// "0%" — it is unknown, and the row draws a moving bar instead of a lie.
    static func fraction(bytes: Int64, total: Int64?) -> Double? {
        guard let total, total > 0, bytes > 0 else { return nil }
        return min(1, max(0, Double(bytes) / Double(total)))
    }

    static func percentText(bytes: Int64, total: Int64?) -> String? {
        guard let fraction = fraction(bytes: bytes, total: total) else { return nil }
        return "\(Int((fraction * 100).rounded()))%"
    }

    static func bytesText(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: max(0, bytes))
    }

    static func speedText(_ bytesPerSecond: Double) -> String? {
        guard bytesPerSecond >= 1_000 else { return nil }
        return bytesText(Int64(bytesPerSecond)) + "/s"
    }

    /// "18s left" while the total and a speed are both known and the estimate is
    /// sane; nothing rather than a countdown that jumps around.
    static func etaText(bytes: Int64, total: Int64?, speed: Double) -> String? {
        guard let total, total > bytes, speed >= 1_000 else { return nil }
        let seconds = Double(total - bytes) / speed
        guard seconds.isFinite, seconds < 6 * 60 * 60 else { return nil }
        if seconds < 60 { return "\(max(1, Int(seconds.rounded())))s left" }
        return "\(Int((seconds / 60).rounded()))m left"
    }

    /// Most recently written first: the download that is moving is the one to show.
    static func sorted(_ items: [DownloadItem]) -> [DownloadItem] {
        items.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.name < $1.name }
    }

    /// A new speed sample, smoothed so the number does not flicker. The first
    /// sample has no interval to divide by and keeps the previous value.
    static func speed(previous: Double, bytes: Int64, lastBytes: Int64, seconds: Double) -> Double {
        guard seconds > 0, bytes >= lastBytes else { return previous }
        let sample = Double(bytes - lastBytes) / seconds
        return previous <= 0 ? sample : previous * 0.7 + sample * 0.3
    }

    static let archiveSuffixes = [".zip", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz", ".tar"]

    static func isArchiveName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return archiveSuffixes.contains { lower.hasSuffix($0) && lower.count > $0.count }
    }

    static func isArchive(_ url: URL) -> Bool {
        isArchiveName(url.lastPathComponent)
    }
}

/// How long a freshly shown panel is held before the close rules apply.
/// A click on the notch starts with the pointer already at the panel, so the
/// animation is the only thing to wait for — the closing delay then governs.
/// A show from the menu bar starts with the pointer elsewhere and keeps a
/// floor, so the panel cannot appear and vanish before it has been reached.
enum PanelHold {
    static func afterShow(grace: Bool, motion: TimeInterval) -> TimeInterval {
        grace ? max(2, motion + 0.08) : motion + 0.08
    }
}

/// Which window a launch should put up. A fresh install gets the welcome once;
/// an update gets What's New once per version; anything else stays out of the way.
enum OnboardingPresentation: Equatable { case welcome, whatsNew, none }

enum OnboardingPlan {
    static let pageCount = 4

    static func presentation(hasOnboarded: Bool, lastSeenVersion: String, currentVersion: String) -> OnboardingPresentation {
        if !hasOnboarded { return .welcome }
        if lastSeenVersion != currentVersion { return .whatsNew }
        return .none
    }

    static func next(_ page: Int) -> Int { min(pageCount - 1, max(0, page + 1)) }
    static func previous(_ page: Int) -> Int { max(0, min(pageCount - 1, page - 1)) }
    static func isLast(_ page: Int) -> Bool { page >= pageCount - 1 }
    static func title(for page: Int) -> String {
        switch page {
        case 0: return "Welcome"
        case 1: return "Opening it"
        case 2: return "Permissions"
        default: return "Your sections"
        }
    }
}

/// What the update window says. Rewrite these when the version changes —
/// `release.sh` bumps the number, and this list is the part a person reads.
enum WhatsNew {
    static let notes = [
        "**An island on every display** — secondary monitors keep their own pill, hover previews in place, and volume overlays follow your pointer.",
        "**System telemetry inspector & process controls** — inspect CPU, memory, thermal and network cards, and Activate, Reveal, or Quit top processes.",
        "**Screen Watch freeze, snapshots & live OCR** — pause any watched window, save a PNG snapshot, or extract text from Screen Watch, Camera Mirror, and Shelf images.",
        "**Focus soundscapes, streaks & Reminder filters** — ambient audio, daily streaks, priority badges, list filters, and 1-click Focus from any task.",
        "**Shelf power actions & smart auto-peek** — Quick Look preview, 1-click archive extraction, Clipboard pin filters/transforms, and 2-minute meeting auto-peek.",
    ]
}

/// Per-app volume rules, kept free of Core Audio so they can be asserted.
enum MixerVolume {
    /// The amplitude the mixer applies. Squared so half the slider looks like half.
    static func amplitude(percent: Double) -> Double {
        let clamped = min(100, max(0, percent)) / 100
        return clamped * clamped
    }

    /// An app at full is never tapped: it plays exactly as macOS plays it.
    static func wantsTap(percent: Double) -> Bool {
        percent < 99.5
    }
}

/// Privacy panes are addressed by anchor rather than by guessing the window layout.
enum PrivacyPane {
    static let accessibility = "Privacy_Accessibility"
    static let automation = "Privacy_Automation"
    static let calendars = "Privacy_Calendars"
    static let reminders = "Privacy_Reminders"
    static func url(_ anchor: String) -> URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }
}

/// One privacy-grant state for every service that asks for one. The two names
/// below are what the panel and its Settings rows already speak.
enum AccessState: Equatable { case notDetermined, granted, denied }
typealias CalendarAccess = AccessState
typealias ReminderAccess = AccessState

/// What Island needs from EventKit, with no EventKit types in the tested core.
struct CalendarEventSnapshot: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let location: String
    let calendarName: String
    let calendarID: String
    let colorHex: String
    let url: URL?
    /// The EventKit identifier and recurrence flag are what Calendar's own URL scheme needs.
    let calendarItemIdentifier: String
    let recurring: Bool

    init(id: String, title: String, start: Date, end: Date, allDay: Bool = false,
         location: String = "", calendarName: String = "", calendarID: String = "",
         colorHex: String = "#8E8E93", url: URL? = nil,
         calendarItemIdentifier: String = "", recurring: Bool = false) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.location = location
        self.calendarName = calendarName
        self.calendarID = calendarID
        self.colorHex = colorHex
        self.url = url
        self.calendarItemIdentifier = calendarItemIdentifier
        self.recurring = recurring
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled event" : trimmed
    }
    func isRunning(at now: Date) -> Bool { !allDay && start <= now && now < end }
}

/// The calendars shown in Settings; Island only ever reads them.
struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let source: String
    let colorHex: String
    let isBirthday: Bool

    init(id: String, title: String, source: String = "", colorHex: String = "#8E8E93", isBirthday: Bool = false) {
        self.id = id
        self.title = title
        self.source = source
        self.colorHex = colorHex
        self.isBirthday = isBirthday
    }
}

enum CalendarAgendaScope: String, CaseIterable, Equatable {
    case upcoming
    case today
    case tomorrow

    var title: String {
        switch self {
        case .upcoming: return "Next"
        case .today: return "Today"
        case .tomorrow: return "Tomorrow"
        }
    }
}

/// An hour and minute read out of one token: "13:00", "1pm", "5:30pm", "@9am". Shared by the
/// reminder tail and the event range, so a time is read the same way in both.
struct ClockTime: Equatable {
    let hour: Int
    let minute: Int

    init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.hour = hour
        self.minute = minute
    }

    init?(_ token: String) {
        var text = token.lowercased()
        if text.hasPrefix("@") { text.removeFirst() }
        // Named hours, before the numeric grammar, because they carry no digits at all.
        switch text {
        case "noon", "midday": self = ClockTime(hour: 12, minute: 0)!; return
        case "midnight": self = ClockTime(hour: 0, minute: 0)!; return
        case "morning": self = ClockTime(hour: 9, minute: 0)!; return
        case "afternoon": self = ClockTime(hour: 14, minute: 0)!; return
        case "evening", "night": self = ClockTime(hour: 20, minute: 0)!; return
        case "eod", "cob", "endofday": self = ClockTime(hour: 18, minute: 0)!; return
        default: break
        }
        var meridiem: String?
        if text.hasSuffix("am") || text.hasSuffix("pm") {
            meridiem = String(text.suffix(2))
            text = String(text.dropLast(2))
        }
        // "3.30pm" is a time with a dot where the colon goes — common enough to read, and it
        // cannot be anything else once a meridiem follows it.
        if meridiem != nil, text.contains(".") { text = text.replacingOccurrences(of: ".", with: ":") }
        // "0930" and "2130" are 24-hour times written flat. A year is never a time, so the
        // range that names years is excluded rather than turned into 20:26.
        if meridiem == nil, text.count == 4, text.allSatisfy({ $0.isNumber }), let flat = Int(text),
           !(2000...2100).contains(flat) {
            let hour = flat / 100
            let minute = flat % 100
            guard let checked = ClockTime(hour: hour, minute: minute) else { return nil }
            self = checked
            return
        }
        guard text.contains(":") || meridiem != nil else { return nil }
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard let hourText = parts.first, let hourValue = Int(hourText) else { return nil }
        var minute = 0
        if parts.count == 2 {
            guard let value = Int(parts[1]), value >= 0, value <= 59 else { return nil }
            minute = value
        }
        var hour = hourValue
        if let meridiem {
            guard hour >= 1, hour <= 12 else { return nil }
            hour = meridiem == "pm" ? (hour % 12) + 12 : hour % 12
        }
        guard let checked = ClockTime(hour: hour, minute: minute) else { return nil }
        self = checked
    }
}

/// A quick-added event before EventKit sees it. `start` carries only a date when `allDay`;
/// `end` is only set when the line gave a range, so the store can fall back to one hour.
struct CalendarDraft: Equatable {
    let title: String
    let start: DateComponents
    let end: DateComponents?
    let allDay: Bool
    var repeats: ReminderPlanner.Repeat? = nil
}

enum CalendarPlanner {
    /// The notch and preview only speak up when an event is close enough to act on.
    static let focusWindow: TimeInterval = 60 * 60
    static let alertLead: TimeInterval = 10 * 60
    /// How long a quick-added event runs when a time was written but not an end.
    static let defaultEventMinutes: Double = 60

    static func upcoming(_ events: [CalendarEventSnapshot], now: Date, limit: Int = 3) -> [CalendarEventSnapshot] {
        guard limit > 0 else { return [] }
        let live = events.filter { $0.end > now }.sorted { lhs, rhs in
            // Timed events are actionable; all-day entries fill the remaining row if there is room.
            if lhs.allDay != rhs.allDay { return !lhs.allDay }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
        }
        return Array(live.prefix(limit))
    }

    static func events(for scope: CalendarAgendaScope, in events: [CalendarEventSnapshot], now: Date) -> [CalendarEventSnapshot] {
        let allLive = upcoming(events, now: now, limit: max(1, events.count))
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday),
              let endOfTomorrow = calendar.date(byAdding: .day, value: 2, to: startOfToday) else {
            return allLive
        }
        switch scope {
        case .upcoming:
            return allLive
        case .today:
            return allLive.filter { $0.start < startOfTomorrow && $0.end > now }
        case .tomorrow:
            return allLive.filter { $0.start >= startOfTomorrow && $0.start < endOfTomorrow }
        }
    }

    static func runningProgress(for event: CalendarEventSnapshot, now: Date) -> Double? {
        guard !event.allDay, event.isRunning(at: now) else { return nil }
        let duration = event.end.timeIntervalSince(event.start)
        guard duration > 0 else { return nil }
        return min(1, max(0, now.timeIntervalSince(event.start) / duration))
    }

    /// The same meeting can arrive twice when an invite hits two calendars. Keep one, preferring
    /// the copy that carries a meeting link, then the one with a location.
    static func deduplicated(_ events: [CalendarEventSnapshot]) -> [CalendarEventSnapshot] {
        var best: [String: CalendarEventSnapshot] = [:]
        var order: [String] = []
        func score(_ event: CalendarEventSnapshot) -> Int {
            (event.url != nil ? 4 : 0) + (event.location.isEmpty ? 0 : 2) + (event.calendarName.isEmpty ? 0 : 1)
        }
        for event in events {
            let key = "\(event.displayTitle.lowercased())|\(event.start.timeIntervalSince1970)|\(event.end.timeIntervalSince1970)"
            if let current = best[key] {
                if score(event) > score(current) { best[key] = event }
            } else {
                best[key] = event
                order.append(key)
            }
        }
        return order.compactMap { best[$0] }
    }

    /// All-day events belong in the list but never drive a countdown.
    static func focused(_ events: [CalendarEventSnapshot], now: Date) -> CalendarEventSnapshot? {
        upcoming(events, now: now, limit: max(1, events.count)).first { event in
            guard !event.allDay else { return false }
            return event.start <= now || event.start.timeIntervalSince(now) <= focusWindow
        }
    }

    /// "12m", "1h", "now" — short enough for a 36pt wing beside the notch.
    static func compactBadge(for event: CalendarEventSnapshot, now: Date) -> String? {
        guard !event.allDay, event.end > now else { return nil }
        if event.start <= now { return "now" }
        let remaining = event.start.timeIntervalSince(now)
        guard remaining <= focusWindow else { return nil }
        let minutes = max(1, Int((remaining / 60).rounded(.up)))
        if minutes <= 59 { return "\(minutes)m" }
        return "\(max(1, Int((Double(minutes) / 60).rounded())))h"
    }

    /// A typed line becomes an event. The tail grammar is the reminder parser's — one due
    /// date and an optional time range — so "Lunch friday 13:00 to 15:00" is a timed event,
    /// "Trip 12 Dec" is all-day, and a line with no date at all lands on the next full hour.
    static func draft(from text: String, now: Date, calendar: Calendar = .current) -> CalendarDraft? {
        guard let parsed = ReminderPlanner.parseDraft(text, now: now, calendar: calendar) else { return nil }
        guard let due = parsed.due else {
            let target = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
            var parts = calendar.dateComponents([.year, .month, .day, .hour], from: target)
            parts.minute = 0
            parts.second = 0
            return CalendarDraft(title: parsed.title, start: parts, end: nil, allDay: false,
                                 repeats: parsed.repeats)
        }
        return CalendarDraft(title: parsed.title, start: due, end: parsed.end, allDay: due.hour == nil,
                             repeats: parsed.repeats)
    }

    /// The badge beside the event field, in the words the row will use once it exists.
    static func draftLabel(_ draft: CalendarDraft, now: Date, calendar: Calendar = .current) -> String {
        let when = whenLabel(draft, now: now, calendar: calendar)
        guard let repeats = draft.repeats, !when.isEmpty else { return when }
        return "\(repeats.title) · \(when)"
    }

    private static func whenLabel(_ draft: CalendarDraft, now: Date, calendar: Calendar) -> String {
        guard let date = calendar.date(from: draft.start) else { return "" }
        if let end = draft.end, let endDate = calendar.date(from: end) {
            // A run of days names both ends, because "Mon 9 Nov" alone would hide the Friday.
            if draft.allDay, let lastDay = calendar.date(byAdding: .day, value: -1, to: endDate),
               calendar.startOfDay(for: lastDay) > calendar.startOfDay(for: date) {
                return "\(dayText(date, calendar: calendar)) – \(dayText(lastDay, calendar: calendar)) · all day"
            }
            // A range says the day and both ends; the start time is in the range already.
            let day = ReminderPlanner.dueLabel(
                for: ReminderSnapshot(id: "", title: draft.title, due: date, hasTime: false),
                now: now, calendar: calendar)
            if calendar.startOfDay(for: endDate) > calendar.startOfDay(for: date) {
                return "\(dayText(date, calendar: calendar)) \(ReminderPlanner.timeText(date)) – \(dayText(endDate, calendar: calendar)) \(ReminderPlanner.timeText(endDate))"
            }
            return "\(day) \(ReminderPlanner.timeText(date))–\(ReminderPlanner.timeText(endDate))"
        }
        let parts = ReminderSnapshot(id: "", title: draft.title, due: date, hasTime: !draft.allDay)
        let label = ReminderPlanner.dueLabel(for: parts, now: now, calendar: calendar)
        return draft.allDay ? "\(label) · all day" : label
    }

    /// "Mon 9 Nov" — short enough for a badge, and it never says "Tomorrow" for the far end
    /// of a span, which would read as two different days.
    static func dayText(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: date)
    }

    /// Human wording for the panel and activity card; "Tomorrow" beats "in 18h" for a 9am event.
    /// Day boundaries come from the `now` it is given, not from the clock — the same rule
    /// `dueLabel` follows, so a label always describes the time it was asked about.
    static func relativeLabel(for event: CalendarEventSnapshot, now: Date, calendar: Calendar = .current) -> String {
        if event.allDay { return "All day" }
        if event.start <= now { return event.end > now ? "now" : "ended" }
        let minutes = max(1, Int((event.start.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes <= 59 { return "in \(minutes)m" }
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)).map { calendar.startOfDay(for: $0) }
        if let tomorrowStart, calendar.startOfDay(for: event.start) == tomorrowStart { return "Tomorrow" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "in \(hours)h" : "in \(hours)h \(rest)m"
    }

    /// The single earliest event that has just entered the ten-minute lead window.
    static func alert(_ events: [CalendarEventSnapshot], now: Date, alerted: Set<String>,
                      lead: TimeInterval = alertLead) -> CalendarEventSnapshot? {
        events.filter { event in
            !event.allDay && event.start > now && event.start.timeIntervalSince(now) <= lead && !alerted.contains(event.id)
        }.min { $0.start < $1.start }
    }

    /// A web link carried by the event, or one written into its location field.
    static func meetingURL(for event: CalendarEventSnapshot) -> URL? {
        if let url = event.url, isWeb(url) { return url }
        guard let regex = linkPattern else { return nil }
        let range = NSRange(event.location.startIndex..., in: event.location)
        guard let match = regex.firstMatch(in: event.location, range: range),
              let swiftRange = Range(match.range, in: event.location) else { return nil }
        var text = String(event.location[swiftRange])
        while let last = text.last, ".,;:!?)]}\"'".contains(last) { text.removeLast() }
        guard let url = URL(string: text), isWeb(url) else { return nil }
        return url
    }

    static func isJoinable(_ event: CalendarEventSnapshot, now: Date, within: TimeInterval = 15 * 60) -> Bool {
        guard !event.allDay else { return false }
        return meetingURL(for: event) != nil && isSoon(event, now: now, within: within)
    }

    private static let linkPattern = try? NSRegularExpression(pattern: #"https?://[^\s<>"']+"#, options: [.caseInsensitive])

    private static func isWeb(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        return scheme == "http" || scheme == "https"
    }

    static func isSoon(_ event: CalendarEventSnapshot, now: Date, within: TimeInterval = 15 * 60) -> Bool {
        event.end > now && (event.start <= now || event.start.timeIntervalSince(now) <= within)
    }

    private static let shortTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
    static func timeText(_ date: Date) -> String { shortTime.string(from: date) }

    static func detail(for event: CalendarEventSnapshot, now: Date) -> String {
        var parts: [String] = []
        if event.isRunning(at: now) { parts.append("Until \(timeText(event.end))") }
        if !event.location.isEmpty { parts.append(event.location) }
        if !event.calendarName.isEmpty { parts.append(event.calendarName) }
        return parts.joined(separator: " · ")
    }

    /// Computes a Focus session duration in minutes (`1...180`) for a calendar event:
    /// remaining minutes when the event is currently running, full event duration when upcoming,
    /// or `fallback` for all-day/ended events.
    static func focusMinutes(for event: CalendarEventSnapshot, now: Date, fallback: Int = 25) -> Int {
        let clampedFallback = min(180, max(1, fallback))
        guard !event.allDay, event.end > now else { return clampedFallback }
        let seconds = event.start <= now
            ? event.end.timeIntervalSince(now)
            : event.end.timeIntervalSince(event.start)
        let minutes = Int((seconds / 60).rounded(.up))
        guard minutes > 0 else { return clampedFallback }
        return min(180, max(1, minutes))
    }

    /// Plain-text summary line suitable for copying to the clipboard.
    static func summaryText(for event: CalendarEventSnapshot) -> String {
        var parts = [event.displayTitle]
        if event.allDay {
            parts.append("All day")
        } else {
            parts.append("\(timeText(event.start))–\(timeText(event.end))")
        }
        if !event.location.isEmpty {
            parts.append(event.location)
        }
        return parts.joined(separator: " · ")
    }
}

/// Calendar's private-but-stable URL scheme opens one event. Non-recurring events use the item
/// identifier alone; recurring occurrences need the occurrence start in UTC before the identifier.
enum CalendarLinker {
    static func url(for event: CalendarEventSnapshot) -> URL? {
        guard !event.calendarItemIdentifier.isEmpty else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        let identifier = event.calendarItemIdentifier.addingPercentEncoding(withAllowedCharacters: allowed)
            ?? event.calendarItemIdentifier
        var link = "ical://ekevent/"
        if event.recurring { link += utcStart(event.start) + "/" }
        link += identifier + "?method=show&options=more"
        return URL(string: link)
    }

    static func utcStart(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }
}

/// A reminder is intentionally a smaller snapshot than a calendar event: the tab shows the next
/// few incomplete tasks and offers only one write, marking one complete.
struct ReminderSnapshot: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date?
    let hasTime: Bool
    let listName: String
    let listID: String
    let completed: Bool
    let priority: Int

    init(id: String, title: String, due: Date? = nil, hasTime: Bool = false,
         listName: String = "", listID: String = "", completed: Bool = false, priority: Int = 0) {
        self.id = id
        self.title = title
        self.due = due
        self.hasTime = hasTime
        self.listName = listName
        self.listID = listID
        self.completed = completed
        self.priority = priority
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled reminder" : trimmed
    }

    /// EventKit uses RFC 5545 priority: 1–4 High, 5 Medium, 6–9 Low, 0 None.
    var priorityRank: Int {
        switch priority {
        case 1...4: return 3
        case 5: return 2
        case 6...9: return 1
        default: return 0
        }
    }

    var priorityBadge: String? {
        switch priority {
        case 1...4: return "!!!"
        case 5: return "!!"
        case 6...9: return "!"
        default: return nil
        }
    }

    var isHighPriority: Bool { (1...4).contains(priority) }
}

enum ReminderPlanner {
    enum Filter: Equatable {
        case all
        case due
        case list(String)
    }

    /// Today's tasks lead, then older overdue tasks, then later dated tasks, then undated tasks.
    /// Within each bucket, higher-priority tasks surface first when due dates match.
    /// Completed tasks never appear.
    static func upcoming(_ reminders: [ReminderSnapshot], now: Date) -> [ReminderSnapshot] {
        upcoming(reminders, now: now, limit: 3)
    }

    static func upcoming(_ reminders: [ReminderSnapshot], now: Date, limit: Int) -> [ReminderSnapshot] {
        guard limit > 0 else { return [] }
        let active = reminders.filter { !$0.completed }
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now
        func dueSorted(_ values: [ReminderSnapshot]) -> [ReminderSnapshot] {
            values.sorted { a, b in
                let da = a.due ?? .distantFuture
                let db = b.due ?? .distantFuture
                if da != db { return da < db }
                if a.priorityRank != b.priorityRank { return a.priorityRank > b.priorityRank }
                return a.displayTitle.localizedStandardCompare(b.displayTitle) == .orderedAscending
            }
        }
        let today = dueSorted(active.filter { reminder in
            guard let due = reminder.due else { return false }
            return due >= start && due < end
        })
        let overdue = dueSorted(active.filter { reminder in
            guard let due = reminder.due else { return false }
            return due < start
        })
        let later = dueSorted(active.filter { reminder in
            guard let due = reminder.due else { return false }
            return due >= end
        })
        let undated = active.filter { $0.due == nil }.sorted { a, b in
            if a.priorityRank != b.priorityRank { return a.priorityRank > b.priorityRank }
            return a.displayTitle.localizedStandardCompare(b.displayTitle) == .orderedAscending
        }
        return Array((today + overdue + later + undated).prefix(limit))
    }

    static func availableLists(_ reminders: [ReminderSnapshot], limit: Int = 2) -> [String] {
        guard limit > 0 else { return [] }
        var counts: [String: Int] = [:]
        var order: [String] = []
        for item in reminders where !item.completed {
            let name = item.listName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        guard order.count >= 2 else { return [] }
        let sorted = order.sorted { a, b in
            let ca = counts[a] ?? 0
            let cb = counts[b] ?? 0
            if ca != cb { return ca > cb }
            return (order.firstIndex(of: a) ?? 0) < (order.firstIndex(of: b) ?? 0)
        }
        return Array(sorted.prefix(limit))
    }

    static func filtered(_ reminders: [ReminderSnapshot], by filter: Filter, now: Date, calendar: Calendar = .current) -> [ReminderSnapshot] {
        let active = reminders.filter { !$0.completed }
        switch filter {
        case .all:
            return active
        case .due:
            let start = calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? now
            return active.filter { reminder in
                guard let due = reminder.due else { return false }
                return due < end
            }
        case .list(let listName):
            return active.filter { $0.listName == listName }
        }
    }

    static func todayCount(_ reminders: [ReminderSnapshot], now: Date) -> Int {
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now
        return reminders.filter { reminder in
            guard !reminder.completed, let due = reminder.due else { return false }
            return due >= start && due < end
        }.count
    }

    static func headerLabel(_ reminders: [ReminderSnapshot], now: Date) -> String {
        let today = todayCount(reminders, now: now)
        let overdue = overdueCount(reminders, now: now)
        if today > 0 {
            return overdue > 0 ? "\(today) TODAY · \(overdue) OVERDUE" : "\(today) TODAY"
        }
        return overdue > 0 ? "\(overdue) OVERDUE" : "UP NEXT"
    }

    static func dueLabel(for reminder: ReminderSnapshot, now: Date, calendar: Calendar = .current) -> String {
        guard let due = reminder.due else { return "Anytime" }
        // An all-day item is due for the whole day: at 15:00 today's date has not passed.
        if reminder.hasTime ? due < now : calendar.startOfDay(for: due) < calendar.startOfDay(for: now) {
            return "Overdue"
        }
        // Day boundaries are counted from the `now` the caller passed, not from the clock:
        // `Calendar.isDateInToday` consults the real date, so a label built for a passed-in
        // time would flip to "Today" at midnight while the caller still means yesterday.
        let start = calendar.startOfDay(for: now)
        let dueStart = calendar.startOfDay(for: due)
        let days = calendar.dateComponents([.day], from: start, to: dueStart).day ?? 99
        if days == 0 { return reminder.hasTime ? "Today \(timeText(due))" : "Today" }
        if days == 1 { return "Tomorrow" }
        if days < 7 { return weekday(due) }
        return shortDate(due)
    }

    static func overdueCount(_ reminders: [ReminderSnapshot], now: Date, calendar: Calendar = .current) -> Int {
        // The header and the row have to agree: a date with no time is due all day.
        let start = calendar.startOfDay(for: now)
        return reminders.filter { reminder in
            guard !reminder.completed, let due = reminder.due else { return false }
            return reminder.hasTime ? due < now : calendar.startOfDay(for: due) < start
        }.count
    }

    static func normalizedTitle(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(160))
    }

    /// When "tonight" stops meaning tonight: the hour it points at. Past 20:00 there is no
    /// 20:00 left to push a task into, so the word rolls to tomorrow's evening — but at 19:31
    /// it still means tonight, which a half-hour-early cutoff was getting wrong.
    static let eveningCutoffMinutes = 20 * 60

    private static func minutesIntoDay(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func day(_ date: Date, atMinutes minutes: Int, calendar: Calendar) -> DateComponents {
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        parts.second = 0
        return parts
    }

    /// The fixed pushes a task row offers. Free of EventKit and of the wall clock, so the
    /// arithmetic is asserted rather than eyeballed; the title follows the same rule, so a
    /// menu never offers "Tonight" at ten past ten at night.
    enum Snooze: Int, CaseIterable {
        case inTwoHours, tonight, tomorrowMorning, nextWeek

        func title(now: Date, calendar: Calendar = .current) -> String {
            switch self {
            case .inTwoHours: return "In 2 hours"
            case .tonight:
                return isEveningAhead(now: now, calendar: calendar) ? "Tonight" : "Tomorrow evening"
            case .tomorrowMorning: return "Tomorrow morning"
            case .nextWeek: return "Next week"
            }
        }

        func due(now: Date, calendar: Calendar = .current) -> DateComponents {
            switch self {
            case .inTwoHours:
                let target = calendar.date(byAdding: .minute, value: 120, to: now) ?? now
                var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: target)
                parts.second = 0
                return parts
            case .tonight:
                let base = isEveningAhead(now: now, calendar: calendar)
                    ? now
                    : (calendar.date(byAdding: .day, value: 1, to: now) ?? now)
                return day(base, atMinutes: 20 * 60, calendar: calendar)
            case .tomorrowMorning:
                let base = calendar.date(byAdding: .day, value: 1, to: now) ?? now
                return day(base, atMinutes: 9 * 60, calendar: calendar)
            case .nextWeek:
                let base = calendar.date(byAdding: .day, value: 7, to: now) ?? now
                return day(base, atMinutes: 9 * 60, calendar: calendar)
            }
        }

        private func isEveningAhead(now: Date, calendar: Calendar) -> Bool {
            minutesIntoDay(now, calendar: calendar) < eveningCutoffMinutes
        }
    }

    /// How much of a completed reminder's title the undo pill can show before the
    /// header runs out of room. The pill sits on one 14pt line beside the count and
    /// the Open Reminders link, so the title gives way, not the buttons.
    static let undoTitleLimit = 22

    static func undoTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Untitled reminder" }
        guard trimmed.count > undoTitleLimit else { return trimmed }
        let cut = String(trimmed.prefix(undoTitleLimit - 1)).trimmingCharacters(in: .whitespaces)
        return cut + "…"
    }

    /// A quick-added reminder split into what the user meant as a name and what they meant
    /// as a date. `due` is nil when they typed no date at all; `end` is set only when the
    /// line wrote a time range, which a reminder ignores and an event uses as its end.
    struct Draft: Equatable {
        let title: String
        let due: DateComponents?
        var end: DateComponents? = nil
        var repeats: Repeat? = nil
    }

    /// How often a line asks for the thing to happen again. Pure data — EventKit is told about
    /// it in one place, so the grammar stays testable without a calendar store.
    enum Repeat: Equatable {
        case daily(Int)
        /// Weekly on those days, 1 = Sunday … 7 = Saturday. Empty means the start's own day.
        case weekly(every: Int, weekdays: [Int])
        case monthly(Int)

        static let weekdays: [Int] = [2, 3, 4, 5, 6]

        /// The badge's words, and the row's, so a line cannot create a repeat it does not name.
        var title: String {
            switch self {
            case .daily(let every):
                return every == 1 ? "Every day" : "Every \(every) days"
            case .weekly(let every, let days):
                let names = days.compactMap { Self.shortWeekdayNames[$0] }
                if every > 1 {
                    return days.isEmpty ? "Every \(every) weeks" : "Every \(every) weeks on \(names.joined(separator: ", "))"
                }
                if days.isEmpty { return "Every week" }
                if days == Self.weekdays { return "Every weekday" }
                if days.count == 1, let day = days.first, let long = Self.longWeekdayNames[day] {
                    return "Every \(long)"
                }
                return "Every \(names.joined(separator: ", "))"
            case .monthly(let every):
                return every == 1 ? "Every month" : "Every \(every) months"
            }
        }

        static let shortWeekdayNames: [Int: String] = [
            1: "Sun", 2: "Mon", 3: "Tue", 4: "Wed", 5: "Thu", 6: "Fri", 7: "Sat",
        ]
        static let longWeekdayNames: [Int: String] = [
            1: "Sunday", 2: "Monday", 3: "Tuesday", 4: "Wednesday", 5: "Thursday",
            6: "Friday", 7: "Saturday",
        ]
    }

    // MARK: - What the tail of the line can name

    private enum DayTarget: Equatable {
        /// Days from today: 0 is today, 1 tomorrow.
        case offset(Int)
        /// Tonight, which means 20:00 unless a time is written as well.
        case evening
        /// A weekday, 1 = Sunday … 7 = Saturday. `skipThisWeek` is "next friday".
        case weekday(Int, skipThisWeek: Bool)
        /// A day of a month, with a year when one was written. A month and day already
        /// behind us means next year.
        case fixed(year: Int?, month: Int, day: Int)
        /// A day of the month on its own ("the 12th"), this month or the next.
        case ordinal(Int)
        /// "this weekend" (the coming Saturday) or "next weekend" (the one after it).
        case weekend(skipThisWeek: Bool)
        /// "end of month": the last day of this month.
        case monthEnd
        /// "in 2 hours": minutes from now, time included.
        case relative(minutes: Int)
    }

    private static let monthNumbers: [String: Int] = [
        "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
        "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7,
        "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9, "oct": 10,
        "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
    ]

    private static let weekdayNumbers: [String: Int] = [
        "sun": 1, "sunday": 1, "mon": 2, "monday": 2, "tue": 3, "tues": 3, "tuesday": 3,
        "wed": 4, "weds": 4, "wednesday": 4, "thu": 5, "thur": 5, "thurs": 5, "thursday": 5,
        "fri": 6, "friday": 6, "sat": 7, "saturday": 7,
    ]

    private static let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?)]}\"'”’…")
    private static let leadingPunctuation = CharacterSet(charactersIn: "([{\"'“‘")

    /// A token as it reads once the punctuation typed around it is set aside. "tomorrow."
    /// and "3pm," are the same words as "tomorrow" and "3pm"; a full stop is not a time zone.
    private static func cleaned(_ token: String) -> String {
        var scalars = Array(token.unicodeScalars)
        while let last = scalars.last, trailingPunctuation.contains(last) { scalars.removeLast() }
        while let first = scalars.first, leadingPunctuation.contains(first) { scalars.removeFirst() }
        return String(String.UnicodeScalarView(scalars))
    }

    /// Words that join a date to a time. Consumed only after something has already been read
    /// off the tail, so a title that merely contains one keeps every word.
    private static func isConnector(_ token: String) -> Bool {
        switch cleaned(token).lowercased() {
        case "at", "by", "on", "@", "the", "from", "to", "until", "till", "til", "this": return true
        default: return false
        }
    }

    /// Words and marks that join the two ends of a range. Between two days they make a span
    /// ("monday to friday"); between two times, a `WrittenRange`.
    private static func isRangeJoin(_ token: String) -> Bool {
        switch cleaned(token).lowercased() {
        case "to", "until", "till", "til", "through", "thru", "-", "–", "—", "→": return true
        default: return false
        }
    }

    /// Multi-word phrases that mean one thing. Folded left to right, longest match first, so
    /// "end of the month" becomes one token and the title loses all four words together.
    private static func foldedPhrases(_ words: [String]) -> [String] {
        let table: [String: String] = [
            "end of day": "eod", "end of the day": "eod",
            "end of week": "eow", "end of the week": "eow",
            "end of month": "eom", "end of the month": "eom",
            "this weekend": "thisweekend", "next weekend": "nextweekend",
        ]
        var out: [String] = []
        var index = 0
        while index < words.count {
            var folded = false
            for size in stride(from: min(4, words.count - index), through: 2, by: -1) {
                let phrase = words[index..<(index + size)]
                    .map { cleaned($0).lowercased() }
                    .joined(separator: " ")
                if let token = table[phrase] {
                    out.append(token)
                    index += size
                    folded = true
                    break
                }
            }
            if !folded {
                out.append(words[index])
                index += 1
            }
        }
        return out
    }

    /// "in a week", "for an hour" — the article is a one.
    private static func articlesToNumbers(_ words: [String]) -> [String] {
        guard words.count > 1 else { return words }
        var out = words
        for index in 1..<out.count {
            guard ["in", "for"].contains(cleaned(out[index - 1]).lowercased()) else { continue }
            switch cleaned(out[index]).lowercased() {
            case "a", "an": out[index] = "1"
            default: break
            }
        }
        return out
    }

    /// "Lunch at 3" — a bare hour straight after "at" is a time, and the shape is unambiguous
    /// even without a meridiem. 1–7 read as afternoon, 8–12 as written, which is how people
    /// speak; "Room 3" and "Buy 2" have no "at" and stay numbers.
    private static func bareHoursAfterAt(_ words: [String]) -> [String] {
        guard words.count > 1 else { return words }
        var out = words
        for index in 1..<out.count {
            let previous = cleaned(out[index - 1]).lowercased()
            let followsAt = previous == "at"
            let followsDay = weekdayNumbers[previous] != nil || ["today", "tomorrow", "tonight", "tmrw", "tmr"].contains(previous)
            let precedesDay = index + 1 < out.count
                && (weekdayNumbers[cleaned(out[index + 1]).lowercased()] != nil
                    || ["today", "tomorrow", "tonight"].contains(cleaned(out[index + 1]).lowercased()))
            guard followsAt || followsDay || precedesDay else { continue }
            guard let hour = Int(cleaned(out[index])), (1...12).contains(hour) else { continue }
            // "at 3pm", "at 3:30" and "at 3 30" are already times or are not a lone hour.
            if index + 1 < out.count, ClockTime(cleaned(out[index + 1])) != nil { continue }
            out[index] = hour <= 7 ? "\(hour)pm" : (hour == 12 ? "12pm" : "\(hour)am")
        }
        return out
    }

    /// "for 2 hours", "for 90 mins", "for an hour": how long the thing lasts, in minutes.
    private static func writtenDuration(in words: inout [String]) -> Int? {
        guard words.count >= 3 else { return nil }
        for index in stride(from: words.count - 3, through: 0, by: -1) {
            guard cleaned(words[index]).lowercased() == "for" else { continue }
            guard let amount = Int(cleaned(words[index + 1])), amount > 0, amount <= 24 * 60 else { continue }
            let scale: Int
            switch cleaned(words[index + 2]).lowercased() {
            case "minute", "minutes", "min", "mins": scale = 1
            case "hour", "hours", "hr", "hrs": scale = 60
            default: continue
            }
            words.removeSubrange(index...(index + 2))
            return amount * scale
        }
        return nil
    }

    /// "every monday", "weekdays", "every 2 weeks", "every mon, wed and fri" — a repeat, and the
    /// day the run starts on when the phrase named one.
    private static func writtenRepeat(in words: inout [String]) -> (spec: Repeat, start: DayTarget?)? {
        func firstIndex(of tokens: [String]) -> Int? {
            words.firstIndex { tokens.contains(cleaned($0).lowercased()) }
        }

        if let at = firstIndex(of: ["daily", "everyday"]) {
            words.remove(at: at)
            return (.daily(1), .offset(0))
        }
        if let at = firstIndex(of: ["weekdays", "everyweekday"]) {
            words.remove(at: at)
            return (.weekly(every: 1, weekdays: Repeat.weekdays), nil)
        }
        if let at = firstIndex(of: ["weekly", "everyweek"]) {
            words.remove(at: at)
            return (.weekly(every: 1, weekdays: []), nil)
        }
        if let at = firstIndex(of: ["monthly", "everymonth"]) {
            words.remove(at: at)
            return (.monthly(1), nil)
        }

        guard let every = firstIndex(of: ["every", "each"]) else { return nil }
        var cursor = every + 1

        // "every 2 weeks"
        if cursor + 1 < words.count, let amount = Int(cleaned(words[cursor])), (1...52).contains(amount) {
            let unit = cleaned(words[cursor + 1]).lowercased()
            let spec: Repeat?
            switch unit {
            case "day", "days": spec = .daily(amount)
            case "week", "weeks": spec = .weekly(every: amount, weekdays: [])
            case "month", "months": spec = .monthly(amount)
            default: spec = nil
            }
            if let spec {
                words.removeSubrange(every...(cursor + 1))
                return (spec, .offset(0))
            }
        }

        // "every weekday", "every day", "every month"
        if cursor < words.count {
            switch cleaned(words[cursor]).lowercased() {
            case "weekday", "weekdays":
                words.removeSubrange(every...cursor)
                return (.weekly(every: 1, weekdays: Repeat.weekdays), .offset(0))
            case "day", "days":
                words.removeSubrange(every...cursor)
                return (.daily(1), .offset(0))
            case "week", "weeks":
                words.removeSubrange(every...cursor)
                return (.weekly(every: 1, weekdays: []), .offset(0))
            case "month", "months":
                words.removeSubrange(every...cursor)
                return (.monthly(1), .offset(0))
            default: break
            }
        }

        // "every monday", "every mon, wed and fri", "every monday to friday"
        var days: [Int] = []
        var ranged = false
        var expectDay = true
        while cursor < words.count {
            let token = cleaned(words[cursor]).lowercased()
            if expectDay {
                guard let weekday = weekdayNumbers[token] else { break }
                days.append(weekday)
                expectDay = false
                cursor += 1
                continue
            }
            if [",", "and", "&"].contains(token) {
                expectDay = true
                cursor += 1
                continue
            }
            if isRangeJoin(token) {
                ranged = true
                expectDay = true
                cursor += 1
                continue
            }
            break
        }
        guard let first = days.first, cursor > every else { return nil }
        var weekdays = days
        if ranged, days.count == 2, days[1] > days[0] {
            weekdays = Array(days[0]...days[1])
        }
        words.removeSubrange(every..<cursor)
        return (.weekly(every: 1, weekdays: Array(Set(weekdays)).sorted()),
                .weekday(first, skipThisWeek: false))
    }

    /// A "13:00 to 15:00" written anywhere near the end, and the words it occupies.
    private struct WrittenRange {
        let start: ClockTime
        let end: ClockTime
        let range: Range<Int>
    }

    /// Reads date and time words out of the tail of a quick-add line: "Send report tomorrow
    /// 3pm", "Standup wednesday at 9:30", "Renew 12 Dec", "Invoice 12/12 at 4pm",
    /// "Call mom in 2 hours", "Review 13:00 to 15:00 tomorrow". Only the tail is read, so a
    /// title that contains a date word in the middle is left alone, and a token that does
    /// not parse ("25:00", a bare "2") stays part of the title rather than becoming a wrong
    /// date. A line carrying two dates or two times is refused rather than guessed at.
    static func parseDraft(_ raw: String, now: Date, calendar: Calendar = .current) -> Draft? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // A line of punctuation is not a reminder; neither is a space with a full stop in it.
        guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        var words = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)

        // Phrases that are one idea in several words are folded before anything is read, so the
        // words that named a date leave the title together instead of one at a time.
        words = foldedPhrases(words)
        words = articlesToNumbers(words)
        let duration = writtenDuration(in: &words)
        words = bareHoursAfterAt(words)
        var repeatSpec: Repeat?
        var repeatStart: DayTarget?
        if let found = writtenRepeat(in: &words) {
            repeatSpec = found.spec
            repeatStart = found.start
        }

        // A joining word left dangling at the end ("Meet 13:00 to") is noise, not a title.
        while words.count > 1, let last = words.last, isConnector(last) {
            words.removeLast()
        }

        // "5 pm" is one time written with a space; fold it before scanning the tail.
        if words.count >= 2, let hour = Int(words[words.count - 2]), hour >= 1, hour <= 12 {
            let meridiem = cleaned(words[words.count - 1]).lowercased()
            if meridiem == "am" || meridiem == "pm" {
                words[words.count - 2] += meridiem
                words.removeLast()
            }
        }

        // A range is read first, and removed whole, so the day can sit on either side of it.
        var range: WrittenRange?
        if let found = writtenRange(in: words) {
            range = found
            words.removeSubrange(found.range)
        }

        var clock = range?.start
        var target: DayTarget?
        var spanStart: DayTarget?
        var joined = false
        var consumed = false

        // Walk the tail until it stops teaching anything: a time, a date, a weekday, a
        // relative phrase, or a joining word between them. A day on both sides of a joining
        // word is a span — "monday to friday", "12 Dec to 15 Dec" — so a run of days is one
        // line rather than two dates that contradict each other.
        while let last = words.last {
            let token = cleaned(last)
            if target == nil, let span = inTokenDaySpan(token) {
                spanStart = span.start
                target = span.end
                words.removeLast()
                consumed = true
                continue
            }
            if let parsed = ClockTime(token) {
                if clock == nil { clock = parsed; words.removeLast(); consumed = true; continue }
                break
            }
            if let found = trailingDay(words, now: now, calendar: calendar) {
                if target == nil {
                    target = found.target
                    words.removeLast(found.tokens)
                    consumed = true
                    joined = false
                    continue
                }
                if spanStart == nil, joined {
                    spanStart = found.target
                    words.removeLast(found.tokens)
                    joined = false
                    continue
                }
                break
            }
            if consumed, isConnector(token) || isRangeJoin(token) {
                joined = isRangeJoin(token)
                words.removeLast()
                continue
            }
            break
        }

        // A second date left at the end means the line contradicts itself. Picking
        // one of the two is how "tomorrow friday" became a reminder due Friday called
        // "tomorrow"; refusing leaves the whole line as the title, which says what happened.
        if let last = words.last {
            let token = cleaned(last)
            if ClockTime(token) != nil || trailingDay([token], now: now, calendar: calendar) != nil {
                guard let title = normalizedTitle(trimmed) else { return nil }
                return Draft(title: title, due: nil)
            }
        }

        // A list of days with no "every" in front of it ("monday, wednesday and friday") is
        // three dates, not one: half of it in the title and the last one as the date is the
        // worst of both. The whole line stays a title.
        if words.count >= 2, [",", "and", "&"].contains(cleaned(words[words.count - 1]).lowercased()) {
            let before = cleaned(words[words.count - 2]).lowercased()
            if weekdayNumbers[before] != nil || monthNumbers[before] != nil || ordinalDay(before) != nil {
                guard let title = normalizedTitle(trimmed) else { return nil }
                return Draft(title: title, due: nil)
            }
        }

        guard target != nil || clock != nil || repeatStart != nil else {
            // No date found: the title is what is left once a dangling joining word is gone.
            let remaining = words.isEmpty ? trimmed : words.joined(separator: " ")
            guard let title = normalizedTitle(remaining) else { return nil }
            return Draft(title: title, due: nil)
        }

        let title = words.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:·—-"))
        guard let normalized = normalizedTitle(title) else { return nil }

        // A span starts at the day written first, which the backward walk reads last; a repeat
        // that named days starts on the first of them when nothing else said when.
        guard var resolved = resolve(spanStart ?? target ?? repeatStart, clock: clock, now: now, calendar: calendar) else { return nil }
        if let clock {
            resolved.hour = clock.hour
            resolved.minute = clock.minute
            resolved.second = 0
        }

        // The end of a range is the same day as the start unless that leaves it before the
        // start, in which case it crosses midnight. An end equal to the start is no range at
        // all: the caller's default duration is more honest than a zero-length event.
        var endComponents: DateComponents?
        if spanStart != nil, let target, let startDate = calendar.date(from: resolved) {
            // A span runs from the first day to the last one. Its end is resolved against the
            // start, not against today: "friday to monday" means the Monday after that Friday,
            // and "12 Dec to 15 Dec" keeps its year.
            let startDay = calendar.startOfDay(for: startDate)
            let lastDay = resolve(target, clock: nil, now: startDay, calendar: calendar)
                .flatMap { calendar.date(from: $0) }
                .map { calendar.startOfDay(for: $0) }
            if let lastDay, lastDay > startDay {
                if let range {
                    // Times on both ends: "monday 13:00 to friday 15:00".
                    var parts = calendar.dateComponents([.year, .month, .day], from: lastDay)
                    parts.hour = range.end.hour
                    parts.minute = range.end.minute
                    parts.second = 0
                    if let endDate = calendar.date(from: parts), endDate > startDate { endComponents = parts }
                } else if let clock {
                    // A time on the start only: the span runs to that time on the last day.
                    var parts = calendar.dateComponents([.year, .month, .day], from: lastDay)
                    parts.hour = clock.hour
                    parts.minute = clock.minute
                    parts.second = 0
                    if let endDate = calendar.date(from: parts), endDate > startDate { endComponents = parts }
                } else if let exclusive = calendar.date(byAdding: .day, value: 1, to: lastDay) {
                    // All day: EventKit wants an exclusive end, the day after the last one.
                    var parts = calendar.dateComponents([.year, .month, .day], from: exclusive)
                    parts.hour = 0
                    parts.minute = 0
                    parts.second = 0
                    endComponents = parts
                }
            }
        } else if let range, let startDate = calendar.date(from: resolved) {
            var end = calendar.dateComponents([.year, .month, .day], from: startDate)
            end.hour = range.end.hour
            end.minute = range.end.minute
            end.second = 0
            if let endDate = calendar.date(from: end) {
                if endDate == startDate {
                    endComponents = nil
                } else if endDate < startDate,
                          let next = calendar.date(byAdding: .day, value: 1, to: endDate) {
                    var rolled = calendar.dateComponents([.year, .month, .day], from: next)
                    rolled.hour = range.end.hour
                    rolled.minute = range.end.minute
                    rolled.second = 0
                    endComponents = rolled
                } else {
                    endComponents = end
                }
            }
        }

        // The first occurrence has to fall on a day the repeat names: "weekdays 9am" said on a
        // Sunday starts on Monday, not on the next nine o'clock, which would be Sunday.
        if case .weekly(_, let days)? = repeatSpec, !days.isEmpty,
           let startDate = calendar.date(from: resolved) {
            var probe = startDate
            for _ in 0..<8 {
                if days.contains(calendar.component(.weekday, from: probe)) { break }
                guard let next = calendar.date(byAdding: .day, value: 1, to: probe) else { break }
                probe = next
            }
            var parts = calendar.dateComponents([.year, .month, .day], from: probe)
            if let hour = resolved.hour {
                parts.hour = hour
                parts.minute = resolved.minute
                parts.second = 0
            }
            resolved = parts
        }

        // A length says when it ends; a span or a range already said so, and wins.
        if let duration, endComponents == nil {
            if resolved.hour == nil {
                // A length implies a start time: the next full hour, the same default an
                // undated event gets.
                if let next = calendar.date(byAdding: .hour, value: 1, to: now) {
                    resolved.hour = calendar.component(.hour, from: next)
                    resolved.minute = 0
                    resolved.second = 0
                }
            }
            if let startDate = calendar.date(from: resolved),
               let endDate = calendar.date(byAdding: .minute, value: duration, to: startDate) {
                endComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: endDate)
            }
        }

        return Draft(title: normalized, due: resolved, end: endComponents, repeats: repeatSpec)
    }

    /// The badge beside the input, in the same words the row will use once it is saved.
    static func draftLabel(_ draft: Draft, now: Date, calendar: Calendar = .current) -> String? {
        guard let due = draft.due, let date = calendar.date(from: due) else { return nil }
        let snapshot = ReminderSnapshot(id: "", title: draft.title, due: date, hasTime: due.hour != nil)
        let label = dueLabel(for: snapshot, now: now, calendar: calendar)
        guard let repeats = draft.repeats else { return label }
        return "\(repeats.title) · \(label)"
    }

    /// Longest match first: "12 dec 2026" before "12 dec", "next friday" before "friday".
    private static func trailingDay(_ words: [String], now: Date,
                                    calendar: Calendar) -> (target: DayTarget, tokens: Int)? {
        for count in stride(from: min(3, words.count), through: 1, by: -1) {
            let slice = words.suffix(count).map { cleaned($0).lowercased() }
            if let target = matchDay(slice, now: now, calendar: calendar) { return (target, count) }
        }
        return nil
    }

    private static func matchDay(_ tokens: [String], now: Date, calendar: Calendar) -> DayTarget? {
        switch tokens.count {
        case 1:
            let token = tokens[0]
            switch token {
            case "today": return .offset(0)
            case "tonight": return .evening
            case "tomorrow", "tmrw", "tmr": return .offset(1)
            case "yesterday": return nil
            case "thisweekend": return .weekend(skipThisWeek: false)
            case "nextweekend": return .weekend(skipThisWeek: true)
            case "eom": return .monthEnd
            case "eow": return .weekday(6, skipThisWeek: false)
            default: break
            }
            if let weekday = weekdayNumbers[token] { return .weekday(weekday, skipThisWeek: false) }
            if monthNumbers[token] != nil { return nil }   // a month needs a day beside it
            if let fixed = compactDate(token) { return fixed }
            if let ordinal = ordinalDay(token) { return .ordinal(ordinal) }
            return nil
        case 2:
            if tokens[0] == "next", let weekday = weekdayNumbers[tokens[1]] {
                return .weekday(weekday, skipThisWeek: true)
            }
            // "this friday" is the coming one — the same day bare "friday" means, said out loud.
            if tokens[0] == "this", let weekday = weekdayNumbers[tokens[1]] {
                return .weekday(weekday, skipThisWeek: false)
            }
            if tokens[0] == "next", tokens[1] == "week" { return .offset(7) }
            if tokens[0] == "this", tokens[1] == "week" { return .offset(0) }
            if let pair = dayMonth(tokens[0], tokens[1]) { return pair }
            return nil
        case 3:
            if tokens[0] == "in", let amount = Int(tokens[1]), amount > 0 {
                switch tokens[2] {
                case "minute", "minutes", "min", "mins": return .relative(minutes: amount)
                case "hour", "hours", "hr", "hrs": return .relative(minutes: amount * 60)
                case "day", "days": return .relative(minutes: amount * 24 * 60)
                case "week", "weeks": return .relative(minutes: amount * 7 * 24 * 60)
                default: return nil
                }
            }
            // "12th of December" — the "of" is how a day and a month are joined in speech.
            if tokens[1] == "of", let pair = dayMonth(tokens[0], tokens[2]) { return pair }
            guard let year = Int(tokens[2]), (2000...2100).contains(year),
                  let pair = dayMonth(tokens[0], tokens[1]) else { return nil }
            switch pair {
            case .fixed(_, let month, let day): return .fixed(year: year, month: month, day: day)
            default: return nil
            }
        default:
            return nil
        }
    }

    /// "12 dec", "dec 12", "12th dec" and "dec 12th" all mean the same day.
    private static func dayMonth(_ first: String, _ second: String) -> DayTarget? {
        if let day = dayNumber(first), let month = monthNumbers[second] {
            return .fixed(year: nil, month: month, day: day)
        }
        if let month = monthNumbers[first], let day = dayNumber(second) {
            return .fixed(year: nil, month: month, day: day)
        }
        return nil
    }

    private static func dayNumber(_ token: String) -> Int? {
        if let value = Int(token) { return (1...31).contains(value) ? value : nil }
        return ordinalDay(token)
    }

    /// "12/12", "12/12/2026", "2026/12/12", "2026-12-12". Day first, as written in Singapore;
    /// an ambiguous "3/4" is read as 3 April. A dot is never a separator and a bare "12-12"
    /// is not a date: both shapes are far more common in titles than in dates.
    private static func compactDate(_ token: String) -> DayTarget? {
        let isoSplit = token.split(separator: "-").map(String.init)
        if isoSplit.count == 3, let year = Int(isoSplit[0]), (2000...2100).contains(year),
           let month = Int(isoSplit[1]), let day = Int(isoSplit[2]), (1...12).contains(month) {
            return .fixed(year: year, month: month, day: day)
        }
        guard token.contains("/") else { return nil }
        let parts = token.split(separator: "/").map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        // 2026/12/12 is the year first, whatever order the rest is written in.
        if parts.count == 3, let year = Int(parts[0]), (2000...2100).contains(year),
           let month = Int(parts[1]), let day = Int(parts[2]), (1...12).contains(month) {
            return .fixed(year: year, month: month, day: day)
        }
        guard let day = Int(parts[0]), let month = Int(parts[1]),
              (1...31).contains(day), (1...12).contains(month) else { return nil }
        var year: Int?
        if parts.count == 3, let written = Int(parts[2]) {
            year = written < 100 ? 2000 + written : written
        }
        return .fixed(year: year, month: month, day: day)
    }

    /// A span written as one word: "monday-friday", "mon–fri". Only weekdays, because a dash
    /// between two numbers is a date ("2026-12-12") or a range of numbers ("Section 3-4").
    private static func inTokenDaySpan(_ token: String) -> (start: DayTarget, end: DayTarget)? {
        for dash in ["-", "–", "—"] where token.contains(dash) {
            let sides = token.components(separatedBy: dash).map { $0.lowercased() }
            guard sides.count == 2,
                  let start = weekdayNumbers[sides[0]],
                  let end = weekdayNumbers[sides[1]] else { continue }
            return (.weekday(start, skipThisWeek: false), .weekday(end, skipThisWeek: false))
        }
        return nil
    }

    /// "12th", "1st", "23rd".
    private static func ordinalDay(_ token: String) -> Int? {
        for suffix in ["st", "nd", "rd", "th"] where token.hasSuffix(suffix) {
            guard let day = Int(token.dropLast(suffix.count)), (1...31).contains(day) else { return nil }
            return day
        }
        return nil
    }

    private static func resolve(_ target: DayTarget?, clock: ClockTime?,
                                now: Date, calendar: Calendar) -> DateComponents? {
        func ymd(_ date: Date) -> DateComponents {
            calendar.dateComponents([.year, .month, .day], from: date)
        }
        func date(year: Int, month: Int, day: Int) -> Date? {
            guard let found = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  calendar.component(.day, from: found) == day else { return nil }
            return found
        }

        guard let target else {
            // A time on its own means the next one: 5pm typed at 23:00 is tomorrow.
            guard let clock else { return nil }
            var parts = ymd(now)
            parts.hour = clock.hour
            parts.minute = clock.minute
            guard let candidate = calendar.date(from: parts) else { return nil }
            let base = candidate > now ? candidate : (calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate)
            var out = ymd(base)
            out.hour = clock.hour
            out.minute = clock.minute
            return out
        }

        let thisYear = calendar.component(.year, from: now)

        switch target {
        case .offset(let days):
            guard let date = calendar.date(byAdding: .day, value: days, to: now) else { return nil }
            return ymd(date)

        case .relative(let minutes):
            guard let date = calendar.date(byAdding: .minute, value: minutes, to: now) else { return nil }
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            parts.second = 0
            return parts

        case .evening:
            // One rule for "tonight", shared with the reschedule menu: 20:00, and once the
            // evening is gone (past `eveningCutoffMinutes`) it is tomorrow's evening. A time
            // written as well decides for itself — "tonight 11pm" said at nine is tonight.
            var base = ymd(now)
            if let clock {
                var probe = base
                probe.hour = clock.hour
                probe.minute = clock.minute
                if let candidate = calendar.date(from: probe), candidate <= now {
                    guard let next = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
                    base = ymd(next)
                }
            } else if minutesIntoDay(now, calendar: calendar) >= eveningCutoffMinutes {
                guard let next = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
                base = ymd(next)
            }
            if clock == nil {
                base.hour = 20
                base.minute = 0
            }
            return base

        case .weekday(let weekday, let skipThisWeek):
            let today = calendar.component(.weekday, from: now)
            var delta = (weekday - today + 7) % 7
            if skipThisWeek { delta += 7 }
            guard var date = calendar.date(byAdding: .day, value: delta, to: now) else { return nil }
            // "wednesday at 3pm", said at 4pm on a Wednesday, means next week — that
            // decision needs the time, so it cannot be made when the word is read.
            if let clock, delta == 0 {
                var parts = ymd(date)
                parts.hour = clock.hour
                parts.minute = clock.minute
                if let candidate = calendar.date(from: parts), candidate <= now {
                    date = calendar.date(byAdding: .day, value: 7, to: date) ?? date
                }
            }
            return ymd(date)

        case .fixed(let year, let month, let day):
            guard var found = date(year: year ?? thisYear, month: month, day: day) else { return nil }
            if year == nil, found < calendar.startOfDay(for: now) {
                guard let next = date(year: thisYear + 1, month: month, day: day) else { return nil }
                found = next
            }
            return ymd(found)

        case .ordinal(let day):
            guard var found = date(year: thisYear, month: calendar.component(.month, from: now), day: day) else { return nil }
            if found < calendar.startOfDay(for: now) {
                let month = calendar.component(.month, from: now)
                let year = month == 12 ? thisYear + 1 : thisYear
                guard let next = date(year: year, month: month == 12 ? 1 : month + 1, day: day) else { return nil }
                found = next
            }
            return ymd(found)

        case .weekend(let skipThisWeek):
            // Saturday is weekday 7. On the weekend itself, "this weekend" is already here.
            let weekday = calendar.component(.weekday, from: now)
            var delta = (7 - weekday + 7) % 7
            if weekday == 7 || weekday == 1 { delta = 0 }
            if skipThisWeek { delta += 7 }
            guard let found = calendar.date(byAdding: .day, value: delta, to: now) else { return nil }
            return ymd(found)

        case .monthEnd:
            guard let days = calendar.range(of: .day, in: .month, for: now) else { return nil }
            let month = calendar.component(.month, from: now)
            if calendar.component(.day, from: now) == days.count { return ymd(now) }
            guard let found = date(year: thisYear, month: month, day: days.count) else { return nil }
            return ymd(found)
        }
    }

    /// Finds "13:00 to 15:00", "1pm-3pm", "from 1 pm til 3 pm" anywhere in the last few
    /// words, so a day written after the range ("13:00-15:00 tomorrow") still counts.
    private static func writtenRange(in words: [String]) -> WrittenRange? {
        let separators: Set<String> = ["to", "until", "till", "til", "-", "–", "—", "→"]
        func bareHour(_ token: String) -> Int? {
            guard let hour = Int(token), (1...12).contains(hour) else { return nil }
            return hour
        }
        func clockText(_ tokens: [String]) -> String {
            let parts = tokens.map { cleaned($0) }
            guard parts.count == 2, ["am", "pm"].contains(parts[1].lowercased()) else {
                return parts.joined()
            }
            return parts[0] + parts[1]
        }
        /// Both sides of a range. A bare hour borrows the other side's meridiem — "2-3pm" is
        /// the afternoon — and moves back twelve hours if that would put it after the end.
        func pair(_ left: [String], _ right: [String]) -> (ClockTime, ClockTime)? {
            let leftText = clockText(left)
            let rightText = clockText(right)
            if let begin = ClockTime(leftText), let finish = ClockTime(rightText) { return (begin, finish) }
            if let finish = ClockTime(rightText), let hour = bareHour(leftText) {
                let afternoon = finish.hour >= 12
                var start = afternoon ? (hour % 12) + 12 : hour % 12
                if start > finish.hour { start -= 12 }
                if let begin = ClockTime(hour: start, minute: 0) { return (begin, finish) }
            }
            if let begin = ClockTime(leftText), let hour = bareHour(rightText) {
                let afternoon = begin.hour >= 12
                var end = afternoon ? (hour % 12) + 12 : hour % 12
                if end < begin.hour { end += 12 }
                if let finish = ClockTime(hour: end, minute: 0) { return (begin, finish) }
            }
            return nil
        }

        var best: WrittenRange?
        let firstIndex = max(0, words.count - 8)
        var index = firstIndex
        while index < words.count {
            if separators.contains(cleaned(words[index]).lowercased()) {
                for left in 1...2 {
                    for right in 1...2 {
                        let start = index - left
                        let stop = index + right
                        guard start >= 0, stop < words.count else { continue }
                        var leftWords = Array(words[start..<index])
                        if let head = leftWords.first, cleaned(head).lowercased() == "from" {
                            leftWords.removeFirst()
                        }
                        guard let (begin, finish) = pair(leftWords, Array(words[(index + 1)...stop])) else { continue }
                        var lower = start
                        if lower > 0, cleaned(words[lower - 1]).lowercased() == "from" { lower -= 1 }
                        best = WrittenRange(start: begin, end: finish, range: lower..<(stop + 1))
                    }
                }
            }
            index += 1
        }

        // A dash inside one token is a range too: "13:00-15:00", "1pm–3pm", "2-3pm".
        for position in stride(from: words.count - 1, through: max(0, words.count - 4), by: -1) {
            let token = cleaned(words[position])
            for dash: Character in ["-", "–", "—"] where token.contains(dash) {
                let halves = token.split(separator: dash).map(String.init)
                guard halves.count == 2, let (begin, finish) = pair([halves[0]], [halves[1]]) else { continue }
                let candidate = WrittenRange(start: begin, end: finish, range: position..<(position + 1))
                if best == nil || (best?.range.lowerBound ?? -1) < position { best = candidate }
            }
        }
        return best
    }

    /// Only a token that carries a colon, a meridiem, or is a named hour is read as a time,
    /// so "Buy 2 apples" keeps its number. A bare hour reaches here only after the space
    /// around "5 pm" was folded.
    private static func clockTime(_ token: String) -> (hour: Int, minute: Int)? {
        guard let clock = ClockTime(token) else { return nil }
        return (clock.hour, clock.minute)
    }

    private static let shortTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter
    }()
    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter
    }()
    static func timeText(_ date: Date) -> String { shortTime.string(from: date) }
    static func shortDate(_ date: Date) -> String { shortDateFormatter.string(from: date) }
    static func weekday(_ date: Date) -> String { weekdayFormatter.string(from: date) }
}

struct AppResourceUsage: Equatable {
    let name: String
    let value: String
    var pid: Int32 = 0
}

/// Reads system CPU, GPU, memory pressure, temperatures, network throughput, disk storage, top apps, and fan telemetry using Darwin and IOKit without external processes.
final class SystemTelemetry: ObservableObject {
    @Published private(set) var cpuPercent: Int = 0
    @Published private(set) var cpuUserPercent: Int = 0
    @Published private(set) var cpuSystemPercent: Int = 0
    @Published private(set) var cpuIdlePercent: Int = 100
    @Published private(set) var cpuTempC: Int = 0
    @Published private(set) var gpuPercent: Int = 0
    @Published private(set) var gpuRendererPercent: Int = 0
    @Published private(set) var gpuTilerPercent: Int = 0
    @Published private(set) var gpuTempC: Int = 0
    @Published private(set) var gpuMemorySummary: String = ""
    @Published private(set) var memoryPercent: Int = 0
    @Published private(set) var memorySummary: String = ""
    @Published private(set) var memoryAppGB: Double = 0
    @Published private(set) var memoryWiredGB: Double = 0
    @Published private(set) var memoryCompressedGB: Double = 0
    @Published private(set) var memoryCachedGB: Double = 0
    @Published private(set) var memoryTotalGB: Double = 0
    @Published private(set) var diskUsedGB: Double = 0
    @Published private(set) var diskFreeGB: Double = 0
    @Published private(set) var diskTotalGB: Double = 0
    @Published private(set) var diskPercent: Int = 0
    @Published private(set) var diskSummary: String = ""
    @Published private(set) var topCPUApps: [AppResourceUsage] = []
    @Published private(set) var topRAMApps: [AppResourceUsage] = []
    @Published private(set) var topCPUAppsSummary: String = ""
    @Published private(set) var topRAMAppsSummary: String = ""
    @Published private(set) var fanRPM: Int = 0
    @Published private(set) var fanPercent: Int = 0
    @Published private(set) var fanSummary: String = ""
    @Published private(set) var hasFans: Bool = false
    @Published private(set) var socTempC: Int = 0
    @Published private(set) var batteryTempC: Int = 0
    @Published private(set) var netDownBytesPerSec: UInt64 = 0
    @Published private(set) var netUpBytesPerSec: UInt64 = 0
    @Published private(set) var netDownText: String = "0 KB/s"
    @Published private(set) var netUpText: String = "0 KB/s"
    @Published private(set) var netTotalDownText: String = "0 MB"
    @Published private(set) var netTotalUpText: String = "0 MB"
    @Published private(set) var netInterfaceSummary: String = "en0"
    @Published private(set) var localIPAddress: String = ""
    @Published private(set) var wifiSignalPercent: Int = 0
    @Published private(set) var wifiRSSI: Int = 0
    @Published private(set) var wifiNoise: Int = 0
    @Published private(set) var wifiTxRateMbps: Int = 0
    @Published private(set) var wifiBandSummary: String = ""
    @Published private(set) var cpuHistory: [Double] = Array(repeating: 0, count: 24)
    @Published private(set) var gpuHistory: [Double] = Array(repeating: 0, count: 24)
    @Published private(set) var netHistory: [Double] = Array(repeating: 0, count: 24)
    @Published private(set) var tempHistory: [Double] = Array(repeating: 0, count: 24)

    var coreCount: Int { ProcessInfo.processInfo.activeProcessorCount }

    private var wantsDetail = true

    /// The panel says what it can draw. Anything it cannot is work nobody sees.
    func setDetailWanted(_ wanted: Bool) { wantsDetail = wanted }

    var thermalStateText: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Normal"
        }
    }

    private var prevCPUTicks: (user: UInt32, sys: UInt32, idle: UInt32, nice: UInt32)?
    private var prevNetSample: (rx: UInt64, tx: UInt64, time: TimeInterval)?
    private var prevAppCPUTime: [String: UInt64] = [:]
    private var prevAppSampleTime: TimeInterval = 0
    private var smcConn: io_connect_t = 0
    private var smcOpened = false

    private struct SMCKeyDataVersion {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }
    private struct SMCPLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }
    private struct SMCKeyInfoData {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }
    private struct SMCKeyData {
        var key: UInt32 = 0
        var vers = SMCKeyDataVersion()
        var pLimitData = SMCPLimitData()
        var keyInfo = SMCKeyInfoData()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (
                        0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    )
    }

    init() {
        openSMCIfNeeded()
        refreshCPU()
    }

    deinit {
        if smcOpened && smcConn != 0 {
            IOServiceClose(smcConn)
        }
    }

    private func openSMCIfNeeded() {
        guard !smcOpened else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        if IOServiceOpen(service, mach_task_self_, 0, &smcConn) == KERN_SUCCESS {
            smcOpened = true
        }
    }

    private static func fourCC(_ str: String) -> UInt32 {
        str.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func readSMCKey(_ key: String) -> (type: UInt32, size: UInt32, bytes: [UInt8])? {
        guard smcOpened, smcConn != 0 else { return nil }
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = Self.fourCC(key)
        input.data8 = 9 // kSMCGetKeyInfo
        var outSize = MemoryLayout<SMCKeyData>.stride
        let kr1 = IOConnectCallStructMethod(smcConn, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outSize)
        guard kr1 == KERN_SUCCESS, output.keyInfo.dataSize > 0 else { return nil }

        let size = output.keyInfo.dataSize
        let dataType = output.keyInfo.dataType
        input.keyInfo.dataSize = size
        input.data8 = 5 // kSMCReadKey
        outSize = MemoryLayout<SMCKeyData>.stride
        let kr2 = IOConnectCallStructMethod(smcConn, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outSize)
        guard kr2 == KERN_SUCCESS else { return nil }

        let rawBytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(min(size, 32)))) }
        return (dataType, size, rawBytes)
    }

    private func readSMCFloat(_ key: String) -> Double? {
        guard let res = readSMCKey(key) else { return nil }
        let fltType = Self.fourCC("flt ")
        let fpe2Type = Self.fourCC("fpe2")
        let sp78Type = Self.fourCC("sp78")
        let ui8Type = Self.fourCC("ui8 ")
        let ui16Type = Self.fourCC("ui16")
        if res.type == fltType, res.bytes.count >= 4 {
            let val = res.bytes.withUnsafeBytes { $0.load(as: Float.self) }
            return val.isFinite ? Double(val) : nil
        } else if res.type == fpe2Type, res.bytes.count >= 2 {
            let raw = (UInt16(res.bytes[0]) << 8) | UInt16(res.bytes[1])
            return Double(raw) / 4.0
        } else if res.type == sp78Type, res.bytes.count >= 2 {
            let raw = Int16(bitPattern: (UInt16(res.bytes[0]) << 8) | UInt16(res.bytes[1]))
            return Double(raw) / 256.0
        } else if res.type == ui8Type, let first = res.bytes.first {
            return Double(first)
        } else if res.type == ui16Type, res.bytes.count >= 2 {
            return Double((UInt16(res.bytes[0]) << 8) | UInt16(res.bytes[1]))
        }
        return nil
    }

    private func readFirstTemperature(_ keys: [String]) -> Int {
        for key in keys {
            if let val = readSMCFloat(key), val >= 20.0 && val <= 118.0 {
                return Int(val.rounded())
            }
        }
        return 0
    }

    static func formatRate(_ bytesPerSec: UInt64) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", Double(bytesPerSec) / 1_048_576.0)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0f KB/s", Double(bytesPerSec) / 1024.0)
        } else {
            return "0 KB/s"
        }
    }

    static func formatBytesTotal(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.0f MB", mb)
    }

    private static func readNetworkCounters() -> (rx: UInt64, tx: UInt64, iface: String, ip: String) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0, "en0", "") }
        defer { freeifaddrs(ifaddr) }
        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var primaryIface = "en0"
        var primaryRx: UInt64 = 0
        var localIP = ""
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp, !isLoopback, let namePtr = cur.pointee.ifa_name {
                let name = String(cString: namePtr)
                if let addr = cur.pointee.ifa_addr {
                    if addr.pointee.sa_family == UInt8(AF_LINK),
                       let data = cur.pointee.ifa_data?.assumingMemoryBound(to: if_data.self),
                       (name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("utun")) {
                        let ib = UInt64(data.pointee.ifi_ibytes)
                        let ob = UInt64(data.pointee.ifi_obytes)
                        rx &+= ib
                        tx &+= ob
                        if ib > primaryRx && name.hasPrefix("en") {
                            primaryRx = ib
                            primaryIface = name
                        }
                    } else if addr.pointee.sa_family == UInt8(AF_INET), name.hasPrefix("en"), localIP.isEmpty {
                        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                            localIP = String(cString: host)
                        }
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        let summary = localIP.isEmpty ? primaryIface : "\(primaryIface) · \(localIP)"
        return (rx, tx, summary, localIP)
    }

    private static var machTimebaseRatio: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info.denom > 0 ? Double(info.numer) / Double(info.denom) : 1.0
    }()

    /// Resolves a clean display name for a process ID using its `.app` bundle path when available,
    /// along with whether this PID is the root `.app/Contents/MacOS/` executable (rather than a nested Helper).
    static func appIdentity(pid: pid_t) -> (name: String, isMainBundleProcess: Bool)? {
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let pathLen = proc_pidpath(pid, &pathBuf, UInt32(MAXPATHLEN))
        if pathLen > 0 {
            let fullPath = String(cString: pathBuf)
            // Find the outermost `.app/` component so Helper processes aggregate into their parent app
            if let range = fullPath.range(of: ".app/") {
                let prefix = fullPath[..<range.lowerBound]
                let suffix = fullPath[range.upperBound...]
                let isMain = suffix.hasPrefix("Contents/MacOS/") && !suffix.contains(".app/")
                if let slash = prefix.lastIndex(of: "/") {
                    let name = String(prefix[prefix.index(after: slash)...])
                    if !name.isEmpty { return (name, isMain) }
                }
            }
            let last = (fullPath as NSString).lastPathComponent
            if !last.isEmpty && !last.hasPrefix("com.apple.") {
                return (last, true)
            }
        }
        var nameBuf = [CChar](repeating: 0, count: 256)
        if proc_name(pid, &nameBuf, UInt32(nameBuf.count)) > 0 {
            let raw = String(cString: nameBuf)
            if !raw.isEmpty { return (raw, false) }
        }
        return nil
    }

    static func appDisplayName(pid: pid_t) -> String? {
        appIdentity(pid: pid)?.name
    }

    /// Returns all active PIDs belonging to `targetName`, with root `.app` executables listed first.
    static func pids(forAppName targetName: String) -> [pid_t] {
        let maxPids = 1024
        var pids = [pid_t](repeating: 0, count: maxPids)
        let bytesReturned = proc_listallpids(&pids, Int32(maxPids * MemoryLayout<pid_t>.stride))
        let count = max(0, Int(bytesReturned) / MemoryLayout<pid_t>.stride)
        var mainPids: [pid_t] = []
        var helperPids: [pid_t] = []
        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0, let id = appIdentity(pid: pid),
                  id.name.caseInsensitiveCompare(targetName) == .orderedSame else { continue }
            if id.isMainBundleProcess {
                mainPids.append(pid)
            } else {
                helperPids.append(pid)
            }
        }
        return mainPids + helperPids
    }

    static func formatAppMemory(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.0f MB", max(1, mb))
    }

    private func sampleAppsAndDisk(now: TimeInterval, force: Bool = false) -> (
        cpuApps: [AppResourceUsage],
        ramApps: [AppResourceUsage],
        cpuSummary: String,
        ramSummary: String,
        diskUsed: Double,
        diskFree: Double,
        diskTotal: Double,
        diskPct: Int,
        diskText: String,
        wifiSigPct: Int,
        wifiRSSI: Int,
        wifiNoise: Int,
        wifiTxMbps: Int,
        wifiBand: String
    )? {
        // Nothing but the System section draws the process table, so a closed panel never walks it.
        guard force || wantsDetail else { return nil }
        let dt = prevAppSampleTime > 0 ? (now - prevAppSampleTime) : 0
        guard force || prevAppSampleTime == 0 || dt >= 2.0 else { return nil }

        // 0. Wi-Fi Signal / Noise / Link Rate via CoreWLAN (zero Location permission required)
        var wSigPct = 0
        var wRSSI = 0
        var wNoise = 0
        var wTx = 0
        var wBand = ""
        if let iface = CWWiFiClient.shared().interface() {
            let rssi = iface.rssiValue()
            let noise = iface.noiseMeasurement()
            let tx = Int(iface.transmitRate().rounded())
            if rssi < 0 && rssi >= -100 {
                wRSSI = rssi
                wNoise = noise
                wSigPct = min(100, max(5, 2 * (rssi + 100)))
            }
            if tx > 0 { wTx = tx }
            if let ch = iface.wlanChannel() {
                let bandStr: String
                switch ch.channelBand {
                case .band2GHz: bandStr = "2.4 GHz"
                case .band5GHz: bandStr = "5 GHz"
                case .band6GHz: bandStr = "6 GHz"
                case .bandUnknown: bandStr = "Wi-Fi"
                @unknown default: bandStr = "Wi-Fi"
                }
                wBand = "\(bandStr) · Ch \(ch.channelNumber)"
            }
        }

        // 1. Disk capacity via root volume resourceValues
        var dUsed: Double = diskUsedGB
        var dFree: Double = diskFreeGB
        var dTotal: Double = diskTotalGB
        var dPct: Int = diskPercent
        var dText: String = diskSummary
        let rootURL = URL(fileURLWithPath: "/")
        if let vals = try? rootURL.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]) {
            let totalBytes = Int64(vals.volumeTotalCapacity ?? 0)
            let availBytes = vals.volumeAvailableCapacityForImportantUsage
                ?? Int64(vals.volumeAvailableCapacity ?? 0)
            if totalBytes > 0 {
                let usedBytes = max(0, totalBytes - availBytes)
                dTotal = Double(totalBytes) / 1_000_000_000.0
                dFree = Double(availBytes) / 1_000_000_000.0
                dUsed = Double(usedBytes) / 1_000_000_000.0
                dPct = min(100, max(0, Int((Double(usedBytes) / Double(totalBytes) * 100.0).rounded())))
                dText = String(format: "%.0f GB free", dFree)
            }
        }

        // 2. Per-app CPU & physical memory footprint via proc_listallpids + proc_pid_rusage
        let maxPids = 1024
        var pids = [pid_t](repeating: 0, count: maxPids)
        let bytesReturned = proc_listallpids(&pids, Int32(maxPids * MemoryLayout<pid_t>.stride))
        let count = max(0, Int(bytesReturned) / MemoryLayout<pid_t>.stride)

        var memByApp: [String: UInt64] = [:]
        var cpuTimeByApp: [String: UInt64] = [:]
        var pidByApp: [String: pid_t] = [:]
        var hasMainPid: Set<String> = []

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }
            var usage = rusage_info_v4()
            let kr = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { ptr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, ptr)
                }
            }
            guard kr == 0 else { continue }
            guard let identity = Self.appIdentity(pid: pid) else { continue }
            let appName = identity.name
            memByApp[appName, default: 0] &+= usage.ri_phys_footprint
            let totalTicks = usage.ri_user_time &+ usage.ri_system_time
            cpuTimeByApp[appName, default: 0] &+= totalTicks
            if identity.isMainBundleProcess {
                if !hasMainPid.contains(appName) || pid < (pidByApp[appName] ?? Int32.max) {
                    pidByApp[appName] = pid
                    hasMainPid.insert(appName)
                }
            } else if !hasMainPid.contains(appName) {
                if let existing = pidByApp[appName] {
                    if pid < existing { pidByApp[appName] = pid }
                } else {
                    pidByApp[appName] = pid
                }
            }
        }

        let topRAM = memByApp
            .sorted { $0.value > $1.value }
            .prefix(3)
            .map { AppResourceUsage(name: $0.key, value: Self.formatAppMemory($0.value), pid: pidByApp[$0.key] ?? 0) }

        var topCPU: [AppResourceUsage] = []
        if dt >= 0.08 && !prevAppCPUTime.isEmpty {
            let coreScale = Double(max(1, coreCount))
            var deltas: [(name: String, pct: Double)] = []
            for (name, ticks) in cpuTimeByApp {
                if let prevTicks = prevAppCPUTime[name], ticks >= prevTicks {
                    let deltaNs = Double(ticks - prevTicks) * Self.machTimebaseRatio
                    let singleCorePct = (deltaNs / 1_000_000_000.0) / dt * 100.0
                    let normalizedPct = min(100.0, singleCorePct / coreScale * 2.5) // Scaled for clean readability
                    if singleCorePct >= 0.3 {
                        deltas.append((name, singleCorePct))
                    }
                    _ = normalizedPct
                }
            }
            deltas.sort { $0.pct > $1.pct }
            topCPU = deltas.prefix(3).map { item in
                let formatted = item.pct >= 10 ? String(format: "%.0f%%", item.pct) : String(format: "%.1f%%", item.pct)
                return AppResourceUsage(name: item.name, value: formatted, pid: pidByApp[item.name] ?? 0)
            }
        }
        prevAppCPUTime = cpuTimeByApp
        prevAppSampleTime = now

        let cpuSum = topCPU.prefix(2).map { "\($0.name) \($0.value)" }.joined(separator: " · ")
        let ramSum = topRAM.prefix(2).map { "\($0.name) \($0.value)" }.joined(separator: " · ")
        return (topCPU, topRAM, cpuSum, ramSum, dUsed, dFree, dTotal, dPct, dText, wSigPct, wRSSI, wNoise, wTx, wBand)
    }

    func removeTerminatedApp(named name: String) {
        prevAppCPUTime.removeValue(forKey: name)
        topCPUApps.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        topRAMApps.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        topCPUAppsSummary = topCPUApps.prefix(2).map { "\($0.name) \($0.value)" }.joined(separator: " · ")
        topRAMAppsSummary = topRAMApps.prefix(2).map { "\($0.name) \($0.value)" }.joined(separator: " · ")
    }

    func refreshCPU(forceAppSample: Bool = false) {
        var nextCPU: Int?
        var nextUserPct: Int?
        var nextSysPct: Int?
        var nextIdlePct: Int?
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        var cpuInfo = host_cpu_load_info()
        let result = withUnsafeMutablePointer(to: &cpuInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let current = (user: cpuInfo.cpu_ticks.0, sys: cpuInfo.cpu_ticks.1,
                           idle: cpuInfo.cpu_ticks.2, nice: cpuInfo.cpu_ticks.3)
            if let prev = prevCPUTicks {
                let u = Double(current.user >= prev.user ? current.user - prev.user : 0)
                let s = Double(current.sys >= prev.sys ? current.sys - prev.sys : 0)
                let i = Double(current.idle >= prev.idle ? current.idle - prev.idle : 0)
                let n = Double(current.nice >= prev.nice ? current.nice - prev.nice : 0)
                let total = u + s + i + n
                if total > 0 {
                    let usage = ((u + s + n) / total) * 100.0
                    nextCPU = min(100, max(0, Int(usage.rounded())))
                    nextUserPct = min(100, max(0, Int(((u + n) / total * 100.0).rounded())))
                    nextSysPct = min(100, max(0, Int((s / total * 100.0).rounded())))
                    nextIdlePct = max(0, 100 - (nextUserPct ?? 0) - (nextSysPct ?? 0))
                }
            }
            prevCPUTicks = current
        }

        var nextMemPct: Int?
        var nextMemSummary: String?
        var nextAppGB: Double?
        var nextWiredGB: Double?
        var nextCompGB: Double?
        var nextCachedGB: Double?
        var nextTotalGB: Double?
        var stats = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let vmRes = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vmRes == KERN_SUCCESS {
            let pageSize = UInt64(vm_kernel_page_size)
            let totalMem = ProcessInfo.processInfo.physicalMemory
            // Matches macOS Activity Monitor "Memory Used":
            // App Memory (internal_page_count - purgeable_count) + Wired (wire_count) + Compressed (compressor_page_count)
            let appPages = stats.internal_page_count > stats.purgeable_count
                ? UInt64(stats.internal_page_count - stats.purgeable_count)
                : 0
            let wiredPages = UInt64(stats.wire_count)
            let compPages = UInt64(stats.compressor_page_count)
            let cachedPages = UInt64(stats.external_page_count + stats.purgeable_count)
            let usedMem = (appPages + wiredPages + compPages) * pageSize
            if totalMem > 0 {
                nextMemPct = min(100, max(0, Int((Double(usedMem) / Double(totalMem) * 100.0).rounded())))
                let usedGB = Double(usedMem) / 1_073_741_824.0
                let totalGB = Double(totalMem) / 1_073_741_824.0
                nextMemSummary = String(format: "%.1f / %.0f GB", usedGB, totalGB)
                nextAppGB = Double(appPages * pageSize) / 1_073_741_824.0
                nextWiredGB = Double(wiredPages * pageSize) / 1_073_741_824.0
                nextCompGB = Double(compPages * pageSize) / 1_073_741_824.0
                nextCachedGB = Double(cachedPages * pageSize) / 1_073_741_824.0
                nextTotalGB = totalGB
            }
        }

        // GPU utilization via IOAccelerator PerformanceStatistics
        var nextGPUPct = 0
        var nextGPURendererPct = 0
        var nextGPUTilerPct = 0
        var nextGPUMemSummary = ""
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                if let props = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                    let util = (props["Device Utilization %"] as? NSNumber)?.intValue
                        ?? (props["Renderer Utilization %"] as? NSNumber)?.intValue
                        ?? 0
                    if util >= nextGPUPct {
                        nextGPUPct = min(100, max(0, util))
                    }
                    if let rUtil = (props["Renderer Utilization %"] as? NSNumber)?.intValue, rUtil > nextGPURendererPct {
                        nextGPURendererPct = min(100, max(0, rUtil))
                    }
                    if let tUtil = (props["Tiler Utilization %"] as? NSNumber)?.intValue, tUtil > nextGPUTilerPct {
                        nextGPUTilerPct = min(100, max(0, tUtil))
                    }
                    if let inUseBytes = (props["In use system memory"] as? NSNumber)?.uint64Value, inUseBytes > 0 {
                        let gb = Double(inUseBytes) / 1_073_741_824.0
                        if gb >= 1.0 {
                            nextGPUMemSummary = String(format: "%.1f GB VRAM", gb)
                        } else {
                            let mb = Double(inUseBytes) / 1_048_576.0
                            nextGPUMemSummary = String(format: "%.0f MB VRAM", mb)
                        }
                    }
                }
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
        }

        // Fan speed via AppleSMC
        var nextHasFans = false
        var nextFanRPM = 0
        var nextFanPct = 0
        var nextFanSummary = ""
        if let fanCountVal = readSMCFloat("FNum"), Int(fanCountVal) > 0 {
            let fanCount = min(4, Int(fanCountVal))
            nextHasFans = true
            var rpms: [Int] = []
            var maxRPMs: [Double] = []
            for idx in 0..<fanCount {
                if let rpm = readSMCFloat("F\(idx)Ac") {
                    rpms.append(max(0, Int(rpm.rounded())))
                }
                if let maxRpm = readSMCFloat("F\(idx)Mx"), maxRpm > 0 {
                    maxRPMs.append(maxRpm)
                }
            }
            if !rpms.isEmpty {
                nextFanRPM = rpms.reduce(0, +) / rpms.count
                let avgMax = maxRPMs.isEmpty ? 6500.0 : (maxRPMs.reduce(0, +) / Double(maxRPMs.count))
                if avgMax > 0 {
                    nextFanPct = min(100, max(0, Int((Double(nextFanRPM) / avgMax * 100.0).rounded())))
                }
                if rpms.count > 1 {
                    nextFanSummary = rpms.enumerated().map { "F\($0.offset + 1) \($0.element)" }.joined(separator: " · ") + " RPM"
                } else {
                    nextFanSummary = "\(nextFanRPM) RPM"
                }
            }
        }

        // Temperatures via AppleSMC (Apple Silicon M1/M2/M3/M4 & Intel keys)
        let nextCPUTemp = readFirstTemperature(["TPDX", "Tp09", "Tp0T", "Te05", "Tf04", "TCMb", "TC0P", "TC0D", "TW0P"])
        let nextGPUTemp = readFirstTemperature(["TRDX", "Tg05", "Tg0D", "Tg0P", "Tf44", "TCHP"])
        let nextSoCTemp = readFirstTemperature(["TCMb", "Tp0T", "TW0P", "TPDX"])
        let nextBattTemp = readFirstTemperature(["TB0T", "TB1T", "TB2T"])

        // Network throughput via BSD getifaddrs
        let nowTime = Date().timeIntervalSinceReferenceDate
        let counters = Self.readNetworkCounters()
        var nextNetDown: UInt64 = 0
        var nextNetUp: UInt64 = 0
        if let prev = prevNetSample {
            let dt = nowTime - prev.time
            if dt >= 0.25 {
                let dRx = counters.rx >= prev.rx ? counters.rx - prev.rx : 0
                let dTx = counters.tx >= prev.tx ? counters.tx - prev.tx : 0
                nextNetDown = UInt64((Double(dRx) / dt).rounded())
                nextNetUp = UInt64((Double(dTx) / dt).rounded())
                prevNetSample = (counters.rx, counters.tx, nowTime)
            } else {
                nextNetDown = netDownBytesPerSec
                nextNetUp = netUpBytesPerSec
            }
        } else {
            prevNetSample = (counters.rx, counters.tx, nowTime)
        }
        let nextNetDownStr = Self.formatRate(nextNetDown)
        let nextNetUpStr = Self.formatRate(nextNetUp)
        let nextTotalDownStr = Self.formatBytesTotal(counters.rx)
        let nextTotalUpStr = Self.formatBytesTotal(counters.tx)
        let appDiskSample = sampleAppsAndDisk(now: nowTime, force: forceAppSample)

        let applyUpdates = {
            let resolvedCPU = nextCPU ?? self.cpuPercent
            if self.cpuPercent != resolvedCPU { self.cpuPercent = resolvedCPU }
            if let nextUserPct, self.cpuUserPercent != nextUserPct { self.cpuUserPercent = nextUserPct }
            if let nextSysPct, self.cpuSystemPercent != nextSysPct { self.cpuSystemPercent = nextSysPct }
            if let nextIdlePct, self.cpuIdlePercent != nextIdlePct { self.cpuIdlePercent = nextIdlePct }
            if self.cpuTempC != nextCPUTemp { self.cpuTempC = nextCPUTemp }
            if let nextMemPct, self.memoryPercent != nextMemPct { self.memoryPercent = nextMemPct }
            if let nextMemSummary, self.memorySummary != nextMemSummary { self.memorySummary = nextMemSummary }
            if let nextAppGB { self.memoryAppGB = nextAppGB }
            if let nextWiredGB { self.memoryWiredGB = nextWiredGB }
            if let nextCompGB { self.memoryCompressedGB = nextCompGB }
            if let nextCachedGB { self.memoryCachedGB = nextCachedGB }
            if let nextTotalGB { self.memoryTotalGB = nextTotalGB }
            if let appDiskSample {
                if self.topCPUApps != appDiskSample.cpuApps { self.topCPUApps = appDiskSample.cpuApps }
                if self.topRAMApps != appDiskSample.ramApps { self.topRAMApps = appDiskSample.ramApps }
                if self.topCPUAppsSummary != appDiskSample.cpuSummary { self.topCPUAppsSummary = appDiskSample.cpuSummary }
                if self.topRAMAppsSummary != appDiskSample.ramSummary { self.topRAMAppsSummary = appDiskSample.ramSummary }
                if self.diskUsedGB != appDiskSample.diskUsed { self.diskUsedGB = appDiskSample.diskUsed }
                if self.diskFreeGB != appDiskSample.diskFree { self.diskFreeGB = appDiskSample.diskFree }
                if self.diskTotalGB != appDiskSample.diskTotal { self.diskTotalGB = appDiskSample.diskTotal }
                if self.diskPercent != appDiskSample.diskPct { self.diskPercent = appDiskSample.diskPct }
                if self.diskSummary != appDiskSample.diskText { self.diskSummary = appDiskSample.diskText }
                if self.wifiSignalPercent != appDiskSample.wifiSigPct { self.wifiSignalPercent = appDiskSample.wifiSigPct }
                if self.wifiRSSI != appDiskSample.wifiRSSI { self.wifiRSSI = appDiskSample.wifiRSSI }
                if self.wifiNoise != appDiskSample.wifiNoise { self.wifiNoise = appDiskSample.wifiNoise }
                if self.wifiTxRateMbps != appDiskSample.wifiTxMbps { self.wifiTxRateMbps = appDiskSample.wifiTxMbps }
                if self.wifiBandSummary != appDiskSample.wifiBand { self.wifiBandSummary = appDiskSample.wifiBand }
            }
            if self.gpuPercent != nextGPUPct { self.gpuPercent = nextGPUPct }
            if self.gpuRendererPercent != nextGPURendererPct { self.gpuRendererPercent = nextGPURendererPct }
            if self.gpuTilerPercent != nextGPUTilerPct { self.gpuTilerPercent = nextGPUTilerPct }
            if self.gpuTempC != nextGPUTemp { self.gpuTempC = nextGPUTemp }
            if self.gpuMemorySummary != nextGPUMemSummary { self.gpuMemorySummary = nextGPUMemSummary }
            if self.hasFans != nextHasFans { self.hasFans = nextHasFans }
            if self.fanRPM != nextFanRPM { self.fanRPM = nextFanRPM }
            if self.fanPercent != nextFanPct { self.fanPercent = nextFanPct }
            if self.fanSummary != nextFanSummary { self.fanSummary = nextFanSummary }
            if self.socTempC != nextSoCTemp { self.socTempC = nextSoCTemp }
            if self.batteryTempC != nextBattTemp { self.batteryTempC = nextBattTemp }
            if self.netDownBytesPerSec != nextNetDown { self.netDownBytesPerSec = nextNetDown }
            if self.netUpBytesPerSec != nextNetUp { self.netUpBytesPerSec = nextNetUp }
            if self.netDownText != nextNetDownStr { self.netDownText = nextNetDownStr }
            if self.netUpText != nextNetUpStr { self.netUpText = nextNetUpStr }
            if self.netTotalDownText != nextTotalDownStr { self.netTotalDownText = nextTotalDownStr }
            if self.netTotalUpText != nextTotalUpStr { self.netTotalUpText = nextTotalUpStr }
            if self.netInterfaceSummary != counters.iface { self.netInterfaceSummary = counters.iface }
            if self.localIPAddress != counters.ip { self.localIPAddress = counters.ip }

            var ch = self.cpuHistory
            ch.append(Double(resolvedCPU) / 100.0)
            if ch.count > 24 { ch.removeFirst(ch.count - 24) }
            self.cpuHistory = ch

            var gh = self.gpuHistory
            gh.append(Double(nextGPUPct) / 100.0)
            if gh.count > 24 { gh.removeFirst(gh.count - 24) }
            self.gpuHistory = gh

            var th = self.tempHistory
            let normTemp = nextCPUTemp > 0 ? min(1.0, max(0.0, Double(nextCPUTemp - 25) / 75.0)) : 0
            th.append(normTemp)
            if th.count > 24 { th.removeFirst(th.count - 24) }
            self.tempHistory = th

            var nh = self.netHistory
            // Normalize network sparkline against 10 MB/s ceiling with soft log curve
            let totalNet = Double(nextNetDown + nextNetUp)
            let netFrac = totalNet > 0 ? min(1.0, log10(1.0 + totalNet / 10_240.0) / 3.0) : 0.0
            nh.append(netFrac)
            if nh.count > 24 { nh.removeFirst(nh.count - 24) }
            self.netHistory = nh
        }
        if Thread.isMainThread {
            applyUpdates()
        } else {
            DispatchQueue.main.async(execute: applyUpdates)
        }
    }
}

/// Battery notifications are edge-triggered: one power-source HUD per transition, one low warning
/// per discharge cycle, and a second at ten percent. Charging resets the warning ladder.
struct BatteryWatch {
    enum Event: Equatable {
        case power(Int, charging: Bool)
        case low(Int)
    }

    private(set) var lowNotified = false
    private(set) var criticalNotified = false

    mutating func update(battery: Int, charging: Bool, hadBattery: Bool, wasCharging: Bool) -> [Event] {
        guard hadBattery else { return [] }
        if charging != wasCharging {
            if charging {
                lowNotified = false
                criticalNotified = false
            }
            // Do not stack a low warning on the same refresh as the power transition.
            return [.power(battery, charging: charging)]
        }
        if charging {
            lowNotified = false
            criticalNotified = false
            return []
        }
        if battery <= 10, !criticalNotified {
            criticalNotified = true
            lowNotified = true
            return [.low(battery)]
        }
        if battery <= 20, !lowNotified {
            lowNotified = true
            return [.low(battery)]
        }
        return []
    }
}

/// macOS moves volume and brightness in sixteen equal steps. Snapping to that grid keeps key
/// presses predictable: a step never overshoots the ends and never drifts off the grid after
/// Island writes a value the system did not choose.
enum HUDStep {
    static let unit = 100.0 / 16
    static func step(_ percent: Double, up: Bool) -> Double {
        let current = (min(100, max(0, percent)) / unit).rounded()
        let target = min(16, max(0, current + (up ? 1 : -1)))
        return ((target * unit) * 100).rounded() / 100
    }
}

enum OutputAnnouncement {
    /// A Bluetooth route change already gets a Bluetooth HUD (connect/disconnect). An extra
    /// "Sound output changed" card on top is the same news twice, so skip it while that HUD is on.
    static func shouldEmitCard(bluetoothRoute: Bool, hudEnabled: Bool) -> Bool {
        !(bluetoothRoute && hudEnabled)
    }
}

/// Expansion feedback is reserved for the full panel: hovering through the preview stays silent,
/// so passing the pointer over the notch on the way somewhere else never buzzes.
enum ExpansionFeedback {
    static func taps(previous: IslandPresentation, next: IslandPresentation) -> Bool {
        next == .full || previous == .full
    }
}

struct MediaQueueTrack: Equatable, Identifiable {
    let id: String
    let title: String
    let artist: String
    let offset: Int

    init(id: String, title: String, artist: String, offset: Int = 1) {
        self.id = id
        self.title = title
        self.artist = artist
        self.offset = offset
    }
}

enum MediaSubmode: String, CaseIterable, Equatable {
    case standard
    case queue
    case lyrics
}

struct LyricLine: Equatable, Identifiable {
    let id: Double
    let time: Double
    let text: String
    let isSynced: Bool

    init(id: Double, time: Double, text: String, isSynced: Bool = true) {
        self.id = id
        self.time = time
        self.text = text
        self.isSynced = isSynced
    }
}

enum LyricsParser {
    static func parse(_ raw: String) -> [LyricLine] {
        guard !raw.isEmpty else { return [] }
        let lines = raw.components(separatedBy: .newlines)
        var parsed: [LyricLine] = []
        var plainIndex = 0.0
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("["), let closingBracket = trimmed.firstIndex(of: "]") {
                let timeStr = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closingBracket])
                let text = String(trimmed[trimmed.index(after: closingBracket)...]).trimmingCharacters(in: .whitespaces)
                let parts = timeStr.split(separator: ":")
                if parts.count == 2, let mins = Double(parts[0]), let secs = Double(parts[1]) {
                    guard !text.isEmpty else { continue }
                    let totalSeconds = mins * 60 + secs
                    parsed.append(LyricLine(id: totalSeconds, time: totalSeconds, text: text, isSynced: true))
                    continue
                }
            }
            parsed.append(LyricLine(id: plainIndex, time: plainIndex, text: trimmed, isSynced: false))
            plainIndex += 1.0
        }
        return parsed
    }

    static func cleanSearchTerm(_ text: String) -> String {
        var result = text
        let patterns = [
            "\\s*\\((?:Official|Lyric|Music|Audio|Visualizer|HD|4K|Live)[^)]*\\)",
            "\\s*\\[(?:Official|Lyric|Music|Audio|Visualizer|HD|4K|Live)[^\\]]*\\]",
            "\\s*-\\s*Topic$"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum QuickControl: String, CaseIterable, Identifiable {
    case volume, output, focus, awake, shortcuts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .volume: return "Volume"
        case .output: return "Sound output"
        case .focus: return "Focus timer"
        case .awake: return "Keep Awake"
        case .shortcuts: return "Apple Shortcut"
        }
    }
    static func normalizedOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return (values + allCases.map(\.rawValue)).filter { QuickControl(rawValue: $0) != nil && seen.insert($0).inserted }
    }
}

struct FocusPreset: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var minutes: Int
    static func defaults(focusMinutes: Int) -> [FocusPreset] {
        [FocusPreset(id: "break", name: "Break", minutes: 5),
         FocusPreset(id: "focus", name: "Focus", minutes: focusMinutes),
         FocusPreset(id: "deep", name: "Deep work", minutes: 50)]
    }
    var validated: FocusPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return FocusPreset(id: id, name: trimmed.isEmpty ? "Focus" : String(trimmed.prefix(18)), minutes: min(180, max(1, minutes)))
    }
}

/// Pointer intent is independent of SwiftUI layout changes during an animation.
struct HoverIntent {
    var entered: TimeInterval?
    var exited: TimeInterval?
    var suppressUntilExit = false

    mutating func action(inside: Bool, expanded: Bool, held: Bool, hoverEnabled: Bool,
                         now: TimeInterval, openDelay: TimeInterval, closeDelay: TimeInterval) -> Bool? {
        if inside {
            exited = nil
            guard !expanded, !held, hoverEnabled, !suppressUntilExit else { entered = nil; return nil }
            if entered == nil { entered = now }
            return now - entered! >= openDelay ? true : nil
        }
        entered = nil
        suppressUntilExit = false
        guard expanded, !held else { exited = nil; return nil }
        if exited == nil { exited = now }
        return now - exited! >= closeDelay ? false : nil
    }

    /// Event-driven pointer tracking still needs one wakeup when a dwell delay
    /// expires. There is never more than one live intent, so one deadline is enough.
    func deadline(openDelay: TimeInterval, closeDelay: TimeInterval) -> TimeInterval? {
        if let entered { return entered + openDelay }
        if let exited { return exited + closeDelay }
        return nil
    }
}

/// Native players publish state changes, and playback position is interpolated
/// between snapshots. A slow safety refresh catches missed notifications without
/// launching osascript every second while Island is collapsed and idle.
enum MediaRefreshPlan {
    static let backgroundInterval = 15

    static func shouldRefresh(poll: Int, presentation: IslandPresentation,
                              tab: Int, player: String) -> Bool {
        if player == "Firefox" { return true }
        if presentation == .preview { return true }
        if presentation == .full && tab == IslandTab.music.rawValue { return true }
        return poll > 0 && poll % backgroundInterval == 0
    }
}

/// Opt-in global shortcut to toggle Island without needing Accessibility permission.
enum GlobalShortcutSpec: String, CaseIterable {
    case off = "Off"
    case optionSpace = "Option-Space"
    case controlOptionSpace = "Control-Option-Space"
    case commandShiftSpace = "Command-Shift-Space"
    case optionI = "Option-I"
    case optionV = "Option-V"
    case commandShiftV = "Command-Shift-V"

    var label: String {
        switch self {
        case .off: return "Off"
        case .optionSpace: return "⌥Space"
        case .controlOptionSpace: return "⌃⌥Space"
        case .commandShiftSpace: return "⌘⇧Space"
        case .optionI: return "⌥I"
        case .optionV: return "⌥V (Clipboard)"
        case .commandShiftV: return "⌘⇧V (Clipboard)"
        }
    }

    /// True when the shortcut should open straight to the Clipboard tab.
    var opensClipboard: Bool {
        self == .optionV || self == .commandShiftV
    }

    /// Carbon virtual key code and modifier mask (`cmdKey = 256`, `shiftKey = 512`, `optionKey = 2048`, `controlKey = 4096`).
    var binding: (keyCode: UInt32, modifiers: UInt32)? {
        switch self {
        case .off: return nil
        case .optionSpace: return (49, 2048)
        case .controlOptionSpace: return (49, 4096 | 2048)
        case .commandShiftSpace: return (49, 256 | 512)
        case .optionI: return (34, 2048)
        case .optionV: return (9, 2048)
        case .commandShiftV: return (9, 256 | 512)
        }
    }

    static func resolve(_ raw: String) -> GlobalShortcutSpec {
        GlobalShortcutSpec(rawValue: raw) ?? .off
    }

    /// Toggles the panel: opens full when compact or preview, collapses when full.
    static func shouldExpand(from presentation: IslandPresentation) -> Bool {
        presentation != .full
    }
}

/// When "Bounce on hover, click to open" is on, hovering the compact notch
/// nudges it outward with a spring instead of opening the preview or full panel;
/// clicking then expands the full panel.
/// One clock for the app's periodic work.
///
/// The panel used to keep a timer per job — 1s for the session, 1.5s for the media-key watchdog,
/// 0.75s for the clipboard, 30s for Bluetooth, 20 minutes for weather — so five wakeups were
/// scheduled where one would do, and every one of them kept firing with the display asleep and
/// nothing on screen to update. A single 1s tick asks this schedule which jobs are due; a sleeping
/// display stops the clock, and the first tick after waking runs each job exactly once.
struct TickSchedule {
    enum Job: String, CaseIterable {
        case session, hud, clipboard, spectrum, bluetooth, weather
    }

    /// Seconds between runs. `.session` is also the base rate of the one timer that drives them all.
    static func interval(_ job: Job) -> TimeInterval {
        switch job {
        case .session: return 1
        case .hud: return 1.5
        // The clipboard used to poll at 0.75s; a 1s base tick cannot resolve finer than itself, and
        // a copy noticed within a second is indistinguishable from one noticed within 0.75s.
        case .clipboard: return 1
        case .spectrum: return 1
        case .bluetooth: return 30
        case .weather: return 20 * 60
        }
    }

    /// Timer callbacks arrive a few milliseconds either side of their deadline, and a job asked for
    /// "1s later" at 0.999s would otherwise slip a whole extra tick.
    static let tolerance: TimeInterval = 0.02

    private var last: [Job: TimeInterval] = [:]
    private(set) var asleep = false

    /// Nothing is dated while asleep, so nothing is "missed" by it.
    mutating func sleep() { asleep = true }

    /// Waking runs every job once, however long the display was away — never once per interval it lasted.
    mutating func wake(at now: TimeInterval) {
        asleep = false
        for job in Job.allCases { last[job] = now - Self.interval(job) }
    }

    /// The jobs whose cadence has elapsed. Each returned job is stamped as run at `now`.
    mutating func due(_ now: TimeInterval) -> [Job] {
        guard !asleep else { return [] }
        var ready: [Job] = []
        for job in Job.allCases {
            let since = last[job] ?? -.greatestFiniteMagnitude
            guard now - since >= Self.interval(job) - Self.tolerance else { continue }
            last[job] = now
            ready.append(job)
        }
        return ready
    }
}

/// How often the system sampler runs, and whether it may walk the process table.
///
/// The per-app sweep is the expensive half — `proc_listallpids` plus a `proc_pid_rusage` for every
/// process it finds — and only the System section draws it. The compact wings need the headline
/// numbers alone, so a closed panel samples a third as often and never enumerates processes.
enum TelemetryCadence {
    static func interval(presentation: IslandPresentation) -> TimeInterval {
        presentation == .compact ? 3 : 1
    }

    static func detailWanted(presentation: IslandPresentation, tab: Int, telemetryMenu: Bool) -> Bool {
        presentation != .compact && (tab == IslandTab.system.rawValue || telemetryMenu)
    }
}

/// A peripheral's battery percentage is a slow number, but it is on screen the moment the panel is.
enum BluetoothPollPlan {
    /// The profile sweep is a `system_profiler` subprocess: every 30 s while the panel can show a
    /// device, every five minutes while it is shut.
    static func interval(presentation: IslandPresentation) -> TimeInterval {
        presentation == .compact ? 300 : 30
    }
}

enum CompactBounce {
    static let widthDelta: CGFloat = 28
    static let heightDelta: CGFloat = 6
    /// Transparent room reserved around the compact pill so a spring overshoot is never clipped by the NSPanel.
    static let stageWidthPad: CGFloat = 56
    static let stageHeightPad: CGFloat = 18

    /// Whether hovering the compact notch should open the panel automatically.
    static func opensOnHover(hoverEnabled: Bool, hoverBounce: Bool) -> Bool {
        hoverEnabled && !hoverBounce
    }

    /// Whether the compact notch should sit in its bounced state.
    static func isBounced(inside: Bool, presentation: IslandPresentation,
                          dropTarget: Bool, hoverBounce: Bool, suppressUntilExit: Bool) -> Bool {
        guard hoverBounce, presentation == .compact, !dropTarget, !suppressUntilExit else { return false }
        return inside
    }

    /// Global mouse-move monitoring is only needed while expanded, bounced, mid-dwell,
    /// or while the pointer is still inside the panel stage (e.g. during post-collapse suppression);
    /// when resting in compact mode away from the notch, `IslandPanel`'s `NSTrackingArea` wakes on `mouseEntered`.
    static func needsGlobalPointerMonitor(expanded: Bool, bounced: Bool, intentActive: Bool, insideStage: Bool = false) -> Bool {
        expanded || bounced || intentActive || insideStage
    }

    static func size(restingWidth: CGFloat, topInset: CGFloat, bounced: Bool) -> CGSize {
        guard bounced else { return CGSize(width: restingWidth, height: topInset) }
        return CGSize(width: restingWidth + widthDelta, height: topInset + heightDelta)
    }

    static func stageSize(restingWidth: CGFloat, topInset: CGFloat, hoverBounce: Bool) -> CGSize {
        guard hoverBounce else { return CGSize(width: restingWidth, height: topInset) }
        return CGSize(width: restingWidth + stageWidthPad, height: topInset + stageHeightPad)
    }
}

/// Detects when a file drag is approaching the top notch so the Shelf + AirDrop drop zone
/// can open before the pointer reaches the narrow compact bar.
enum DragDropRules {
    static let horizontalMargin: CGFloat = 110
    static let verticalMargin: CGFloat = 68

    static func isApproachingNotch(point: CGPoint, notchRect: CGRect) -> Bool {
        guard !notchRect.isEmpty else { return false }
        let zone = notchRect.insetBy(dx: -horizontalMargin, dy: -verticalMargin)
        return zone.contains(point)
    }
}

struct FocusSession: Codable {
    var duration: Int = 25 * 60
    var remaining: Int = 25 * 60
    var deadline: Date?
    var isBreak: Bool = false
    var running: Bool { deadline != nil }
    var hasActivity: Bool { running || (remaining > 0 && remaining < duration) }
    var progress: Double { min(1, max(0, Double(remaining) / Double(max(1, duration)))) }

    init(duration: Int = 25 * 60, remaining: Int = 25 * 60, deadline: Date? = nil, isBreak: Bool = false) {
        self.duration = duration
        self.remaining = remaining
        self.deadline = deadline
        self.isBreak = isBreak
    }

    enum CodingKeys: String, CodingKey {
        case duration, remaining, deadline, isBreak
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        duration = try container.decodeIfPresent(Int.self, forKey: .duration) ?? 25 * 60
        remaining = try container.decodeIfPresent(Int.self, forKey: .remaining) ?? duration
        deadline = try container.decodeIfPresent(Date.self, forKey: .deadline)
        isBreak = try container.decodeIfPresent(Bool.self, forKey: .isBreak) ?? false
    }

    mutating func reset(minutes: Int, isBreak: Bool = false) {
        duration = max(1, minutes) * 60
        remaining = duration
        deadline = nil
        self.isBreak = isBreak
    }
    mutating func startBreak(minutes: Int = 5, now: Date) {
        reset(minutes: minutes, isBreak: true)
        deadline = now.addingTimeInterval(Double(remaining))
    }
    mutating func toggle(now: Date) {
        if deadline != nil { _ = tick(now: now); deadline = nil }
        else { if remaining <= 0 { remaining = duration }; deadline = now.addingTimeInterval(Double(remaining)) }
    }
    @discardableResult mutating func tick(now: Date) -> Bool {
        guard let end = deadline else { return false }
        remaining = max(0, Int(ceil(end.timeIntervalSince(now))))
        if remaining == 0 { deadline = nil; return true }
        return false
    }
    mutating func adjustMinutes(by deltaMinutes: Int, now: Date = Date()) {
        let deltaSeconds = deltaMinutes * 60
        if deadline != nil { _ = tick(now: now) }
        let newRemaining = min(180 * 60, max(60, remaining + deltaSeconds))
        let newDuration = min(180 * 60, max(newRemaining, max(60, duration + deltaSeconds)))
        remaining = newRemaining
        duration = newDuration
        if deadline != nil {
            deadline = now.addingTimeInterval(Double(remaining))
        }
    }
}

struct FocusDailyStats: Codable, Equatable {
    var dateKey: String
    var sessions: Int
    var minutes: Int

    static func dayKey(for date: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }

    static func current(from stored: FocusDailyStats?, now: Date = Date(), calendar: Calendar = .current) -> FocusDailyStats {
        let today = dayKey(for: now, calendar: calendar)
        if let stored, stored.dateKey == today {
            return stored
        }
        return FocusDailyStats(dateKey: today, sessions: 0, minutes: 0)
    }

    func recordingSession(minutes addedMinutes: Int, now: Date = Date(), calendar: Calendar = .current) -> FocusDailyStats {
        var base = Self.current(from: self, now: now, calendar: calendar)
        base.sessions += 1
        base.minutes += max(1, addedMinutes)
        return base
    }
}

/// Edge-triggered detector for sustained runaway CPU load or high SoC temperature.
struct SystemSpikeWatch {
    enum Alert: Equatable {
        case highCPU(percent: Int, topApp: String?)
        case highTemp(celsius: Int, topApp: String?)
    }

    private(set) var consecutiveHighCPU = 0
    private(set) var consecutiveHighTemp = 0
    private(set) var lastAlertAt: Date = .distantPast
    static let requiredTicks = 15
    static let cooldown: TimeInterval = 600

    mutating func update(cpuPercent: Int, tempC: Int, topApp: String?, now: Date = Date()) -> Alert? {
        if cpuPercent >= 90 {
            consecutiveHighCPU += 1
        } else if cpuPercent < 75 {
            consecutiveHighCPU = 0
        }
        if tempC >= 92 {
            consecutiveHighTemp += 1
        } else if tempC < 82 {
            consecutiveHighTemp = 0
        }
        guard now.timeIntervalSince(lastAlertAt) >= Self.cooldown else { return nil }
        if consecutiveHighTemp >= Self.requiredTicks {
            consecutiveHighTemp = 0
            lastAlertAt = now
            return .highTemp(celsius: tempC, topApp: topApp)
        }
        if consecutiveHighCPU >= Self.requiredTicks {
            consecutiveHighCPU = 0
            lastAlertAt = now
            return .highCPU(percent: cpuPercent, topApp: topApp)
        }
        return nil
    }
}

enum FocusTaskPlanner {
    /// Returns the pinned task if it is still incomplete, otherwise the top upcoming incomplete reminder.
    static func resolvedTask(pinnedID: String?, reminders: [ReminderSnapshot], now: Date) -> ReminderSnapshot? {
        let ordered = ReminderPlanner.upcoming(reminders, now: now, limit: max(1, reminders.count))
        if let pinnedID, let pinned = ordered.first(where: { $0.id == pinnedID }) {
            return pinned
        }
        return ordered.first
    }

    /// Cycles to the next incomplete task in priority order, or clears the pin when wrapping past the end.
    static func cycledTaskID(currentID: String?, reminders: [ReminderSnapshot], now: Date) -> String? {
        let ordered = ReminderPlanner.upcoming(reminders, now: now, limit: max(1, reminders.count))
        guard !ordered.isEmpty else { return nil }
        guard let currentID, let idx = ordered.firstIndex(where: { $0.id == currentID }) else {
            return ordered.first?.id
        }
        let next = idx + 1
        return next < ordered.count ? ordered[next].id : ordered.first?.id
    }
}

enum PanelKeyAction: Equatable {
    case selectTab(Int)
    case cycleTab(Int)
    case toggleSectionsGallery
    case focusSearch
    case quickPasteClipboard(Int)
}

enum KeyboardNavigation {
    static func tabForDigit(_ digit: Int, displayTabs: [Int]) -> Int? {
        guard digit >= 1, digit <= 9 else { return nil }
        let index = digit - 1
        guard displayTabs.indices.contains(index) else { return nil }
        return displayTabs[index]
    }

    static func cycledTab(current: Int, displayTabs: [Int], delta: Int) -> Int? {
        guard !displayTabs.isEmpty, delta != 0 else { return nil }
        guard let idx = displayTabs.firstIndex(of: current) else { return displayTabs.first }
        let count = displayTabs.count
        let next = ((idx + delta) % count + count) % count
        return displayTabs[next]
    }

    static func action(characters: String?, command: Bool, option: Bool = false, editingText: Bool,
                       currentTab: Int, displayTabs: [Int]) -> PanelKeyAction? {
        guard let raw = characters?.lowercased(), !raw.isEmpty else { return nil }
        if command {
            if let digit = Int(raw), let target = tabForDigit(digit, displayTabs: displayTabs) {
                return .selectTab(target)
            }
            if raw == "[" {
                if let target = cycledTab(current: currentTab, displayTabs: displayTabs, delta: -1) {
                    return .cycleTab(target)
                }
            }
            if raw == "]" {
                if let target = cycledTab(current: currentTab, displayTabs: displayTabs, delta: 1) {
                    return .cycleTab(target)
                }
            }
            if raw == "g" {
                return .toggleSectionsGallery
            }
            return nil
        }
        if currentTab == IslandTab.clipboard.rawValue, let digit = Int(raw), digit >= 1, digit <= 5 {
            if option || !editingText {
                return .quickPasteClipboard(digit - 1)
            }
        }
        if !editingText && raw == "/" && (currentTab == IslandTab.clipboard.rawValue || currentTab == IslandTab.reminders.rawValue) {
            return .focusSearch
        }
        return nil
    }
}

struct MediaSnapshot {
    static let separator = "\u{1F}"
    let title: String
    let artist: String
    let album: String
    let playing: Bool
    let id: String
    let favorite: Bool?
    let artworkURL: URL?
    let playback: PlaybackTiming
    var key: String { [id, title, artist, album].joined(separator: Self.separator) }
    static func appleScriptLiteral(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    /// Only HTTPS Spotify CDN URLs are accepted for remote album artwork.
    static func validatedArtworkURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "i.scdn.co" || host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com") else {
            return nil
        }
        return url
    }
    /// Verifies `currentItem` in Music is still this track before reading its artwork.
    /// Prefers `persistent ID` (matching `seek` and `toggleFavorite`), falling back to
    /// title/artist/album only when the track carries no persistent ID.
    var artworkMismatchCondition: String {
        if !id.isEmpty {
            return "(persistent ID of currentItem as text) is not \(Self.appleScriptLiteral(id))"
        }
        return "name of currentItem is not \(Self.appleScriptLiteral(title)) or artist of currentItem is not \(Self.appleScriptLiteral(artist)) or album of currentItem is not \(Self.appleScriptLiteral(album))"
    }
    init?(_ text: String) {
        let fields = text.components(separatedBy: Self.separator)
        guard [5, 9, 10, 11].contains(fields.count), !fields[0].isEmpty else { return nil }
        title = fields[0]; artist = fields[1]; album = fields[2]
        playing = fields[3] == "playing"; id = fields[4]
        favorite = fields.count >= 10 ? (fields[9] == "true" ? true : (fields[9] == "false" ? false : nil)) : nil
        artworkURL = fields.count >= 11 ? Self.validatedArtworkURL(fields[10]) : nil
        playback = fields.count >= 9 ? PlaybackTiming(duration: fields[5], position: fields[6], shuffle: fields[7], repeatMode: fields[8]) : PlaybackTiming()
    }
}

/// One axis per gesture; momentum cannot skip extra tracks or keep raising volume.
struct MusicGesture {
    enum Action: Equatable { case volume(Double), next, previous }
    enum Axis { case horizontal, vertical }
    var axis: Axis?
    var x = 0.0
    var y = 0.0
    var fired = false
    var lastTime = -Double.infinity
    mutating func reset() { axis = nil; x = 0; y = 0; fired = false }
    mutating func consume(dx: Double, dy: Double, began: Bool, ended: Bool, momentum: Bool,
                          now: Double, sensitivity: Double, volumeEnabled: Bool,
                          tracksEnabled: Bool, reverseVolume: Bool, reverseTracks: Bool) -> Action? {
        guard !momentum else { return nil }
        if began || now - lastTime > 0.22 { reset() }
        lastTime = now
        defer { if ended { reset() } }
        let dx = reverseTracks ? -dx : dx
        let dy = reverseVolume ? -dy : dy
        x += dx; y += dy
        if axis == nil {
            if abs(x) >= 7 && abs(x) > abs(y) * 1.35 { axis = .horizontal }
            else if abs(y) >= 7 && abs(y) > abs(x) * 1.35 { axis = .vertical }
        }
        switch axis {
        case .horizontal:
            guard tracksEnabled, !fired, abs(x) >= 65 / max(0.4, sensitivity) else { return nil }
            fired = true
            return x > 0 ? .next : .previous
        case .vertical:
            guard volumeEnabled else { return nil }
            let delta = y * 0.18 * sensitivity
            y = 0
            return delta == 0 ? nil : .volume(delta)
        case nil: return nil
        }
    }
}


struct PlaybackTiming {
    var duration = 0.0
    var basePosition = 0.0
    var sampledAt = Date()
    var hasPosition = false
    var shuffle: Bool?
    var repeatMode: String?
    init() {}
    init(duration: String, position: String, shuffle: String, repeatMode: String) {
        func number(_ value: String) -> Double? {
            guard let result = Double(value.replacingOccurrences(of: ",", with: ".")), result.isFinite, result >= 0 else { return nil }
            return result
        }
        self.duration = min(604800, number(duration) ?? 0)
        hasPosition = number(position) != nil
        basePosition = min(self.duration, number(position) ?? 0)
        self.shuffle = shuffle == "true" ? true : (shuffle == "false" ? false : nil)
        self.repeatMode = ["off", "one", "all"].contains(repeatMode) ? repeatMode : (repeatMode == "true" ? "all" : (repeatMode == "false" ? "off" : nil))
    }
    func position(at date: Date, playing: Bool) -> Double {
        min(duration, max(0, basePosition + (playing && hasPosition ? max(0, date.timeIntervalSince(sampledAt)) : 0)))
    }
    static func clock(_ seconds: Double) -> String {
        let value = seconds.isFinite ? Int(min(604800, max(0, seconds))) : 0
        return value >= 3600 ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) : String(format: "%d:%02d", value / 60, value % 60)
    }
}

struct PendingMediaCommand {
    let player: String
    let command: String
    let optional: Bool
    let identity: String?
}


enum ShelfSelection {
    static func select(_ url: URL, files: [URL], selected: Set<URL>, anchor: URL?, extend: Bool, toggle: Bool) -> Set<URL> {
        guard files.contains(url) else { return selected.intersection(files) }
        if extend, let anchor, let start = files.firstIndex(of: anchor), let end = files.firstIndex(of: url) {
            let range = Set(files[min(start, end)...max(start, end)])
            return toggle ? selected.union(range) : range
        }
        if toggle { var result = selected; if !result.insert(url).inserted { result.remove(url) }; return result }
        return [url]
    }
}

/// A login item described as data, so its shape can be asserted without touching the disk.
enum LoginItemSpec {
    static let label = "local.island.desktop.login"
    static let fileName = "local.island.desktop.login.plist"

    static func plist(executable: String) -> [String: Any] {
        ["Label": label,
         "ProgramArguments": [executable],
         "RunAtLoad": true,
         "KeepAlive": false,
         "ProcessType": "Interactive"]
    }

    /// A stored agent stays valid only while it points at this copy of the app.
    static func matches(_ stored: [String: Any], executable: String) -> Bool {
        guard stored["Label"] as? String == label,
              let arguments = stored["ProgramArguments"] as? [String], arguments == [executable] else { return false }
        return stored["RunAtLoad"] as? Bool == true
    }
}

/// Accessibility trust is keyed to the binary hash, so an approved app stops matching after a
/// rebuild while System Settings still lists it with the switch on.
enum HUDGrantHint: Equatable {
    case granted
    case neverGranted
    case lostAfterRebuild

    static func state(trusted: Bool, grantedBefore: Bool) -> HUDGrantHint {
        if trusted { return .granted }
        return grantedBefore ? .lostAfterRebuild : .neverGranted
    }
}

// MARK: - Weather

/// A place the user picked for the weather tab. Coordinates are stored so a refresh never needs
/// location permission; the city is typed once in Settings.
struct WeatherCity: Codable, Equatable, Identifiable {
    let name: String
    let country: String
    let admin1: String?
    let latitude: Double
    let longitude: Double

    var id: String { "\(latitude),\(longitude)" }
    var displayName: String {
        var parts = [name]
        if let admin1, !admin1.isEmpty, admin1 != name { parts.append(admin1) }
        if !country.isEmpty, country != name { parts.append(country) }
        return parts.joined(separator: ", ")
    }

    static let singapore = WeatherCity(name: "Singapore", country: "Singapore", admin1: nil,
                                       latitude: 1.28967, longitude: 103.85007)
    static let presets: [WeatherCity] = [
        .singapore,
        WeatherCity(name: "Tokyo", country: "Japan", admin1: nil, latitude: 35.6895, longitude: 139.69171),
        WeatherCity(name: "London", country: "United Kingdom", admin1: nil, latitude: 51.50853, longitude: -0.12574),
        WeatherCity(name: "New York", country: "United States", admin1: "New York", latitude: 40.71427, longitude: -74.00597),
        WeatherCity(name: "San Francisco", country: "United States", admin1: "California", latitude: 37.77493, longitude: -122.41942),
        WeatherCity(name: "Seoul", country: "South Korea", admin1: nil, latitude: 37.566, longitude: 126.9784)
    ]
}

struct WeatherSnapshot: Codable, Equatable {
    struct Current: Codable, Equatable {
        let time: String
        let temperature: Double
        let apparent: Double
        let humidity: Int
        let code: Int
        let isDay: Bool
        let wind: Double
        var uvIndex: Double? = nil
    }
    struct Hour: Codable, Equatable, Identifiable {
        let time: String
        let temperature: Double
        let code: Int
        let precipitation: Int
        let isDay: Bool
        var id: String { time }
    }
    struct Day: Codable, Equatable, Identifiable {
        let date: String
        let code: Int
        let high: Double
        let low: Double
        let precipitation: Int
        var sunrise: String? = nil
        var sunset: String? = nil
        var uvIndexMax: Double? = nil
        var id: String { date }
    }

    let city: String
    let timezone: String
    let current: Current
    let hourly: [Hour]
    let daily: [Day]
    let fetchedAt: Date
}

enum WeatherUnit: String, CaseIterable, Codable {
    case celsius, fahrenheit
    var label: String { self == .celsius ? "°C" : "°F" }
    var toggled: WeatherUnit { self == .celsius ? .fahrenheit : .celsius }
    func value(_ celsius: Double) -> Double {
        self == .celsius ? celsius : celsius * 9 / 5 + 32
    }
}

enum WeatherCode {
    static func condition(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61, 63, 65: return "Rain"
        case 66, 67: return "Freezing rain"
        case 71, 73, 75, 77: return "Snow"
        case 80, 81, 82: return "Rain showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm with hail"
        default: return "Cloudy"
        }
    }

    static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1: return isDay ? "sun.min.fill" : "moon.fill"
        case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 56, 57: return "cloud.sleet.fill"
        case 61, 63, 65: return "cloud.rain.fill"
        case 66, 67: return "cloud.sleet.fill"
        case 71, 73, 75, 77: return "cloud.snow.fill"
        case 80, 81: return isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 82: return "cloud.heavyrain.fill"
        case 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

enum WeatherPlanner {
    static let savedCitiesLimit = 5

    /// Inserts or promotes `city` to the front of the saved cities list, deduplicating by coordinates (`id`).
    static func insertingCity(_ city: WeatherCity, into list: [WeatherCity], limit: Int = savedCitiesLimit) -> [WeatherCity] {
        var rest = list.filter { $0.id != city.id }
        rest.insert(city, at: 0)
        return Array(rest.prefix(max(1, limit)))
    }

    /// Removes `city` from `list`, always keeping `current` so the list is never empty.
    static func removingCity(_ city: WeatherCity, from list: [WeatherCity], keeping current: WeatherCity) -> [WeatherCity] {
        let filtered = list.filter { $0.id != city.id }
        return filtered.isEmpty ? [current] : filtered
    }

    /// Returns the next saved city after `current` (wrapping around), or `nil` when fewer than 2 cities exist.
    static func nextCity(after current: WeatherCity, in list: [WeatherCity]) -> WeatherCity? {
        guard list.count > 1 else { return nil }
        if let idx = list.firstIndex(where: { $0.id == current.id }) {
            return list[(idx + 1) % list.count]
        }
        return list.first
    }

    static func temperature(_ celsius: Double, unit: WeatherUnit) -> String {
        "\(Int(unit.value(celsius).rounded()))°"
    }

    static func windText(_ kmh: Double, unit: WeatherUnit) -> String {
        if unit == .fahrenheit {
            return "\(Int((max(0, kmh) * 0.621371).rounded())) mph"
        }
        return "\(Int(max(0, kmh).rounded())) km/h"
    }

    static func humidityText(_ percent: Int) -> String {
        "\(min(100, max(0, percent)))%"
    }

    static func highLow(_ day: WeatherSnapshot.Day, unit: WeatherUnit) -> String {
        "\(temperature(day.high, unit: unit)) / \(temperature(day.low, unit: unit))"
    }

    /// Open-Meteo returns the whole day, so start at the current hour rather than midnight.
    static func nextHours(_ snapshot: WeatherSnapshot, limit: Int = 4) -> [WeatherSnapshot.Hour] {
        let cutoff = String(snapshot.current.time.prefix(13))
        return Array(snapshot.hourly.filter { String($0.time.prefix(13)) >= cutoff }.prefix(limit))
    }

    static func nextDays(_ snapshot: WeatherSnapshot, limit: Int = 3) -> [WeatherSnapshot.Day] {
        Array(snapshot.daily.prefix(limit))
    }

    static func hourLabel(_ time: String) -> String { String(time.suffix(5)) }

    static func uvCategory(_ uv: Double) -> String {
        let clamped = max(0, uv)
        if clamped < 3 { return "Low" }
        if clamped < 6 { return "Mod" }
        if clamped < 8 { return "High" }
        if clamped < 11 { return "V.High" }
        return "Extreme"
    }

    static func uvText(_ uv: Double) -> String {
        let val = Int(max(0, uv).rounded())
        return "UV \(val) \(uvCategory(uv))"
    }

    static func sunTimeLabel(_ isoTime: String?) -> String? {
        guard let raw = isoTime?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.count >= 5 else { return nil }
        if let tIndex = raw.firstIndex(of: "T") {
            let afterT = raw[raw.index(after: tIndex)...]
            if afterT.count >= 5 { return String(afterT.prefix(5)) }
        }
        return String(raw.suffix(5))
    }

    static func nextSunEvent(currentISO: String, sunriseISO: String?, sunsetISO: String?) -> (symbol: String, label: String, time: String)? {
        let rise = sunTimeLabel(sunriseISO)
        let set = sunTimeLabel(sunsetISO)
        let nowClock = sunTimeLabel(currentISO) ?? hourLabel(currentISO)
        if let rise, nowClock < rise {
            return ("sunrise.fill", "Sunrise", rise)
        }
        if let set, nowClock < set {
            return ("sunset.fill", "Sunset", set)
        }
        if let rise {
            return ("sunrise.fill", "Sunrise", rise)
        }
        if let set {
            return ("sunset.fill", "Sunset", set)
        }
        return nil
    }

    static func weekday(_ date: String, timezone: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: timezone) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        guard let day = formatter.date(from: date) else { return date }
        formatter.dateFormat = "EEE"
        return formatter.string(from: day)
    }
}

enum PeekKind: Equatable {
    case music
    case download
    case focus
    case calendar
    case watch
}

enum PeekPlanner {
    static func kind(playing: Bool, hasPlayer: Bool, hasDownloads: Bool,
                     hasFocusActivity: Bool, hasCalendarPeek: Bool,
                     calendarUrgent: Bool = false, isWatching: Bool = false) -> PeekKind {
        if isWatching { return .watch }
        if calendarUrgent && hasCalendarPeek { return .calendar }
        if playing { return .music }
        if hasDownloads { return .download }
        if hasFocusActivity { return .focus }
        if !hasPlayer && hasCalendarPeek { return .calendar }
        return .music
    }
}

enum ScreenWatchRules {
    /// Frames per second for a watched window: ten while the panel or its hover preview can draw
    /// it, one while collapsed, where only the peek and the OCR path ever see a frame.
    static func frameRate(panelVisible: Bool) -> Int32 { panelVisible ? 10 : 1 }

    static func shouldIncludeWindow(title: String, appName: String, width: CGFloat, height: CGFloat, isIsland: Bool) -> Bool {
        if isIsland { return false }
        if width < 100 || height < 80 { return false }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanApp = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty && cleanApp.isEmpty { return false }
        return true
    }

    static func targetDimensions(windowWidth: CGFloat, windowHeight: CGFloat, maxWidth: CGFloat = 640, maxHeight: CGFloat = 400) -> (width: Int, height: Int) {
        let w = max(1, windowWidth)
        let h = max(1, windowHeight)
        let aspect = w / h
        if aspect > (maxWidth / maxHeight) {
            let targetW = min(maxWidth, w)
            let targetH = max(1, targetW / aspect)
            return (Int(targetW.rounded()), Int(targetH.rounded()))
        } else {
            let targetH = min(maxHeight, h)
            let targetW = max(1, targetH * aspect)
            return (Int(targetW.rounded()), Int(targetH.rounded()))
        }
    }
}

enum AwakeDuration: Int, CaseIterable, Identifiable {
    case fifteen = 15
    case thirty = 30
    case sixty = 60
    case twoHours = 120
    case indefinite = 0

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .fifteen: return "15 minutes"
        case .thirty: return "30 minutes"
        case .sixty: return "1 hour"
        case .twoHours: return "2 hours"
        case .indefinite: return "Indefinitely"
        }
    }

    static func badgeText(minutes: Int, indefinite: Bool) -> String {
        if indefinite { return "∞" }
        guard minutes > 0 else { return "" }
        if minutes >= 60 {
            let h = minutes / 60
            let m = minutes % 60
            return m == 0 ? "\(h)h" : "\(h)h\(m)m"
        }
        return "\(minutes)m"
    }
}

enum ArtworkPalette {
    /// Picks a vibrant, legible accent color from sampled `(r, g, b)` tuples in `0...1`.
    /// Grayscale, near-black, or near-white covers return `nil` so the user's accent theme stays in charge.
    static func vibrantRGB(samples: [(r: Double, g: Double, b: Double)]) -> (r: Double, g: Double, b: Double)? {
        guard !samples.isEmpty else { return nil }
        var bestScore = 0.0
        var best: (r: Double, g: Double, b: Double)?
        for sample in samples {
            let r = min(1, max(0, sample.r))
            let g = min(1, max(0, sample.g))
            let b = min(1, max(0, sample.b))
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let saturation = maxC > 0 ? delta / maxC : 0
            guard saturation >= 0.22, maxC >= 0.18, minC <= 0.88 else { continue }
            let midBrightness = 1.0 - abs(maxC - 0.68)
            let score = saturation * 1.4 + midBrightness * 0.6
            if score > bestScore {
                bestScore = score
                best = (r, g, b)
            }
        }
        guard let chosen = best else { return nil }
        let peak = max(chosen.r, max(chosen.g, chosen.b))
        let targetPeak = max(0.78, min(0.95, peak))
        let scale = peak > 0 ? targetPeak / peak : 1
        return (
            r: min(1, chosen.r * scale),
            g: min(1, chosen.g * scale),
            b: min(1, chosen.b * scale)
        )
    }
}

/// One picture a screenshot tool saved to disk.
struct ScreenshotItem: Identifiable, Equatable {
    /// The file name: unique inside one folder, and stable across scans.
    let id: String
    let url: URL
    let taken: Date
    let width: Int
    let height: Int
    let bytes: Int
}

/// Everything about tracking screenshots that can be decided without touching the disk, so
/// `test.sh` can pin it against a fixed clock.
enum ScreenshotRules {
    static let limit = 24
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif", "webp"]

    /// Where macOS actually writes them. The `com.apple.screencapture` preference beats the
    /// Desktop default, and it is stored as a path that may begin with a tilde — this Mac has it
    /// set to `~/Screenshots`, so a tab that guessed the Desktop would show an empty list forever.
    static func folder(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                       configured: String? = UserDefaults(suiteName: "com.apple.screencapture")?
                        .string(forKey: "location")) -> URL {
        guard var path = configured?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else {
            return home.appendingPathComponent("Desktop", isDirectory: true)
        }
        if path.hasPrefix("~") { path = home.path + path.dropFirst() }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// The file name is the only signal there is. The folder also holds screen recordings and
    /// whatever else was saved beside them, so the name has to say what it is — an extension on
    /// its own would sweep up every picture on the Desktop.
    static func isScreenshot(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard lower.contains("screenshot") || lower.contains("screen shot") || lower.contains("screen_shot") else {
            return false
        }
        return imageExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// "Screenshot 2026-11-08 at 4.29.18 PM.png" carries the moment it was taken. A file that has
    /// been renamed carries nothing, so it falls back to when it landed on disk.
    static func took(_ name: String, created: Date, calendar: Calendar = .current) -> Date {
        let stem = (name as NSString).deletingPathExtension
        var year: Int?, month: Int?, day: Int?, hour: Int?, minute: Int?, second: Int?
        var meridiem: String?
        for part in stem.split(whereSeparator: { $0 == " " || $0 == "_" }) {
            let token = String(part)
            let lowered = token.lowercased()
            if lowered == "am" || lowered == "pm" { meridiem = lowered; continue }
            let dateBits = token.split(separator: "-")
            if dateBits.count == 3, let y = Int(dateBits[0]), (2000...2100).contains(y),
               let m = Int(dateBits[1]), let d = Int(dateBits[2]) {
                year = y; month = m; day = d
                continue
            }
            let timeBits = token.split(separator: ".")
            if timeBits.count == 3, let h = Int(timeBits[0]), let m = Int(timeBits[1]), let s = Int(timeBits[2]) {
                hour = h; minute = m; second = s
            }
        }
        guard let year, let month, let day, let hour, let minute else { return created }
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.minute = minute
        parts.second = second ?? 0
        // A 12-hour clock with no meridiem would put an evening screenshot in the morning.
        parts.hour = meridiem.map { $0 == "pm" ? (hour % 12) + 12 : hour % 12 } ?? hour
        return calendar.date(from: parts) ?? created
    }

    /// Newest first, and only as many as the panel can scroll through without becoming a filing
    /// cabinet. The folder keeps everything; the tab shows what you just took.
    static func recent(_ items: [ScreenshotItem]) -> [ScreenshotItem] {
        Array(items.sorted { $0.taken > $1.taken }.prefix(limit))
    }

    static func todayCount(_ items: [ScreenshotItem], now: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: now)
        return items.filter { $0.taken >= start }.count
    }

    /// "Today 4:29 PM", "Yesterday 9:12 AM", "Mon 3 Nov", "12 Dec".
    static func stamp(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let start = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        // Screenshots are always behind us, so the distance is signed the other way round.
        let days = abs(calendar.dateComponents([.day], from: start, to: day).day ?? 99)
        if days == 0 { return "Today \(timeText(date, calendar: calendar))" }
        if days == 1 { return "Yesterday \(timeText(date, calendar: calendar))" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = days < 7 ? "EEE h:mm a" : "d MMM"
        return formatter.string(from: date)
    }

    static func timeText(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    static func sizeText(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: Int64(bytes))
    }

    static func dimsText(width: Int, height: Int) -> String {
        guard width > 0, height > 0 else { return "" }
        return "\(width)×\(height)"
    }
}

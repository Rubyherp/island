import AppKit
import Combine
import SwiftUI
import IOKit.ps

final class Preferences: ObservableObject {
    let store: UserDefaults
    @Published var activityCards: Bool { didSet { save() } }
    @Published var hoverEnabled: Bool { didSet { save() } }
    @Published var hoverBounce: Bool { didSet { save() } }
    @Published var hoverTabs: Bool { didSet { save() } }
    /// Round controls beside the expanded panel: sections, pin, mixer, settings,
    /// and the bottom-left one, which is either the collapse chevron or a
    /// section shortcut.
    @Published var cornerControls: Bool { didSet { save() } }
    /// The section the bottom-left circle opens, by `IslandTab` raw value.
    /// `-1` keeps the collapse chevron, which is the default.
    @Published var cornerShortcutTab: Int { didSet { save() } }
    @Published var openDelay: Double { didSet { save() } }
    @Published var closeDelay: Double { didSet { save() } }
    @Published var animationSpeed: Double { didSet { save() } }
    @Published var reduceMotion: Bool { didSet { save() } }
    @Published var accent: String { didSet { save() } }
    @Published var focusMinutes: Int { didSet { save() } }
    @Published var sound: Bool { didSet { save() } }
    @Published var rememberFiles: Bool { didSet { save() } }
    /// Clipboard history is off until the user turns it on: what is on the
    /// pasteboard is often the most private text on the Mac.
    @Published var clipboardHistory: Bool { didSet { save() } }
    @Published var clipboardPaste: Bool { didSet { save() } }
    @Published var downloadsAutoShelf: Bool { didSet { save() } }
    @Published var globalShortcut: String { didSet { save() } }
    @Published var showBattery: Bool { didSet { save() } }
    @Published var showBluetoothBattery: Bool { didSet { save() } }
    @Published var showCPU: Bool { didSet { save() } }
    @Published var showGPU: Bool { didSet { save() } }
    @Published var showRAM: Bool { didSet { save() } }
    @Published var showFanSpeed: Bool { didSet { save() } }
    @Published var showNetwork: Bool { didSet { save() } }
    @Published var showTemp: Bool { didSet { save() } }
    @Published var preferredPlayer: String { didSet { save() } }
    @Published var screenID: String { didSet { save() } }
    /// Every other display keeps a pill of its own. On by default because a second monitor with a
    /// dead strip along its top reads as "the app forgot my screen".
    @Published var islandsOnEveryDisplay: Bool { didSet { save() } }
    @Published var hapticsEnabled: Bool { didSet { save() } }
    @Published var hapticExpansion: Bool { didSet { save() } }
    @Published var hapticControls: Bool { didSet { save() } }
    @Published var hapticVolume: Bool { didSet { save() } }
    @Published var scrollVolume: Bool { didSet { save() } }
    @Published var swipeTracks: Bool { didSet { save() } }
    @Published var compactGestures: Bool { didSet { save() } }
    @Published var reverseVolume: Bool { didSet { save() } }
    @Published var reverseTracks: Bool { didSet { save() } }
    @Published var gestureSensitivity: Double { didSet { save() } }
    @Published var hapticStyle: String { didSet { save() } }
    @Published var beatReactive: Bool { didSet { save() } }
    @Published var compactActivity: Bool { didSet { save() } }
    @Published var calendarCompact: Bool { didSet { save() } }
    @Published var calendarAlerts: Bool { didSet { save() } }
    @Published var calendarLeadMinutes: Int { didSet { save() } }
    @Published var hiddenCalendarIDs: [String] { didSet { save() } }
    @Published var weatherCity: WeatherCity { didSet { save() } }
    @Published var savedWeatherCities: [WeatherCity] { didSet { save() } }
    @Published var weatherUnit: String { didSet { save() } }
    @Published var weatherCompact: Bool { didSet { save() } }
    @Published var instantClose: Bool { didSet { save() } }
    @Published var visualizerStyle: String { didSet { save() } }
    @Published var focusPresets: [FocusPreset] { didSet { save() } }
    @Published var hoverPreview: Bool { didSet { save() } }
    @Published var previewWidth: Double { didSet { save() } }
    @Published var fullWidth: Double { didSet { save() } }
    @Published var controlOrder: [String] { didSet { save() } }
    @Published var hiddenControls: [String] { didSet { save() } }
    @Published var visibleTabs: [Int] { didSet { save() } }
    @Published var tabOrder: [Int] { didSet { save() } }
    @Published var shortcutName: String { didSet { save() } }
    @Published var systemHUD: Bool { didSet { save() } }
    /// Asks GitHub for the latest release once a day. Off means no request leaves the Mac.
    @Published var updateCheck: Bool { didSet { save() } }
    @Published var hudBrightness: Bool { didSet { save() } }
    @Published var launchAtLogin: Bool { didSet { save() } }
    @Published var showMenuBarIcon: Bool { didSet { save() } }
    @Published var artworkAdaptiveTint: Bool { didSet { save() } }
    /// The welcome window has been shown once; a later launch only gets What's New.
    @Published var hasOnboarded: Bool { didSet { save() } }
    /// The version whose notes have been read, so an update shows them once.
    @Published var lastWhatsNewVersion: String { didSet { save() } }
    /// Only used to tell "never granted" apart from "granted, then invalidated by a rebuild".
    @Published var accessibilityGrantedBefore: Bool { didSet { save() } }
    var controls: [QuickControl] { controlOrder.filter { !hiddenControls.contains($0) }.compactMap(QuickControl.init(rawValue:)) }
    var onChange: (() -> Void)?
    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["activityCards": true])
        activityCards = store.bool(forKey: "activityCards")
        store.register(defaults: ["hoverPreview": true, "previewWidth": 360.0, "fullWidth": 480.0])
        hoverPreview = store.bool(forKey: "hoverPreview")
        previewWidth = min(440, max(320, store.double(forKey: "previewWidth")))
        fullWidth = min(600, max(480, store.double(forKey: "fullWidth")))
        controlOrder = QuickControl.normalizedOrder(store.stringArray(forKey: "controlOrder") ?? [])
        hiddenControls = store.stringArray(forKey: "hiddenControls") ?? ["notes", "shortcuts"]
        // Each section joins existing installs once. Its flag preserves a later
        // choice to hide or reorder that section.
        let tabMigrations: [(key: String, tab: IslandTab, insertAt: Int)] = [
            ("calendarTabV1", .calendar, 2),
            ("weatherTabV1", .weather, 3),
            ("reminderTabV1", .reminders, 4),
            ("mixerTabV1", .mixer, 2),
            ("clipboardTabV1", .clipboard, 3),
            ("downloadsTabV1", .downloads, 4),
            ("screenshotsTabV1", .screenshots, 5),
            ("systemTabV1", .system, 6)
        ]
        for migration in tabMigrations where !store.bool(forKey: migration.key) {
            let rawValue = migration.tab.rawValue
            var tabs = store.array(forKey: "visibleTabs") as? [Int] ?? IslandTab.all
            if !tabs.contains(rawValue) { tabs.append(rawValue) }
            store.set(tabs, forKey: "visibleTabs")

            var order = store.array(forKey: "tabOrder") as? [Int] ?? IslandTab.defaultOrder
            if !order.contains(rawValue) {
                order.insert(rawValue, at: min(migration.insertAt, order.count))
            }
            store.set(order, forKey: "tabOrder")
            store.set(true, forKey: migration.key)
        }
        let savedTabs = store.array(forKey: "visibleTabs") as? [Int] ?? IslandTab.all
        let validTabs = Array(Set(savedTabs.filter { IslandTab.all.contains($0) })).sorted()
        visibleTabs = validTabs.isEmpty ? [0] : validTabs
        let savedOrder = (store.array(forKey: "tabOrder") as? [Int] ?? []).filter { IslandTab.all.contains($0) }
        var orderedTabs: [Int] = []
        for index in savedOrder + IslandTab.all where !orderedTabs.contains(index) { orderedTabs.append(index) }
        tabOrder = orderedTabs
        shortcutName = store.string(forKey: "shortcutName") ?? ""
        store.register(defaults: ["beatReactive": true, "compactActivity": true])
        beatReactive = store.bool(forKey: "beatReactive")
        compactActivity = store.bool(forKey: "compactActivity")
        store.register(defaults: ["calendarCompact": true, "calendarAlerts": true, "calendarLeadMinutes": 10])
        calendarCompact = store.bool(forKey: "calendarCompact")
        calendarAlerts = store.bool(forKey: "calendarAlerts")
        calendarLeadMinutes = min(60, max(1, store.integer(forKey: "calendarLeadMinutes")))
        hiddenCalendarIDs = store.stringArray(forKey: "hiddenCalendarIDs") ?? []
        store.register(defaults: ["weatherUnit": WeatherUnit.celsius.rawValue, "weatherCompact": true])
        let loadedCity = store.data(forKey: "weatherCity").flatMap { try? JSONDecoder().decode(WeatherCity.self, from: $0) } ?? .singapore
        weatherCity = loadedCity
        let decodedCities = store.data(forKey: "savedWeatherCities").flatMap { try? JSONDecoder().decode([WeatherCity].self, from: $0) } ?? []
        savedWeatherCities = WeatherPlanner.insertingCity(loadedCity, into: decodedCities)
        weatherUnit = store.string(forKey: "weatherUnit") ?? WeatherUnit.celsius.rawValue
        weatherCompact = store.bool(forKey: "weatherCompact")
        store.register(defaults: ["instantClose": true, "visualizerStyle": "Bars"])
        instantClose = store.bool(forKey: "instantClose")
        visualizerStyle = store.string(forKey: "visualizerStyle") ?? "Bars"
        let savedPresets = store.data(forKey: "focusPresets").flatMap { try? JSONDecoder().decode([FocusPreset].self, from: $0) }
        if let savedPresets, savedPresets.count == 3, Set(savedPresets.map(\.id)).count == 3 {
            focusPresets = savedPresets.map(\.validated)
        } else {
            focusPresets = FocusPreset.defaults(focusMinutes: max(1, store.object(forKey: "focusMinutes") as? Int ?? 25))
        }
        store.register(defaults: ["hapticsEnabled": true, "hapticExpansion": true, "hapticControls": true, "hapticVolume": true, "scrollVolume": true, "swipeTracks": true, "compactGestures": true, "reverseVolume": false, "reverseTracks": false, "gestureSensitivity": 1.0, "hapticStyle": "Subtle"])
        store.register(defaults: ["hasOnboarded": false, "lastWhatsNewVersion": "", "cornerControls": true, "cornerShortcutTab": -1, "hover": true, "hoverBounce": false, "hoverTabs": true, "openDelay": 0.0, "closeDelay": 0.7, "animation": 0.12, "reduceMotion": false, "accent": "Mint", "focusMinutes": 25, "sound": true, "rememberFiles": true, "clipboardPaste": false, "downloadsAutoShelf": false, "globalShortcut": GlobalShortcutSpec.off.rawValue, "showBattery": true, "showBluetoothBattery": true, "showCPU": true, "showGPU": false, "showRAM": false, "showFanSpeed": false, "showNetwork": false, "showTemp": false, "preferredPlayer": "Automatic", "screenID": "auto", "islandsOnEveryDisplay": true, "systemHUD": false, "updateCheck": true, "hudBrightness": true, "launchAtLogin": false, "showMenuBarIcon": true, "artworkAdaptiveTint": true, "accessibilityGrantedBefore": false])
        hapticsEnabled = store.bool(forKey: "hapticsEnabled")
        hapticExpansion = store.bool(forKey: "hapticExpansion")
        hapticControls = store.bool(forKey: "hapticControls")
        hapticVolume = store.bool(forKey: "hapticVolume")
        scrollVolume = store.bool(forKey: "scrollVolume")
        swipeTracks = store.bool(forKey: "swipeTracks")
        compactGestures = store.bool(forKey: "compactGestures")
        reverseVolume = store.bool(forKey: "reverseVolume")
        reverseTracks = store.bool(forKey: "reverseTracks")
        gestureSensitivity = store.double(forKey: "gestureSensitivity")
        hapticStyle = store.string(forKey: "hapticStyle") ?? "Subtle"
        // Apply the user's requested snappier interaction once; later choices persist.
        if !store.bool(forKey: "snappyInteractionV1") {
            store.set(0.0, forKey: "openDelay"); store.set(0.12, forKey: "animation")
            store.set(true, forKey: "snappyInteractionV1")
        }
        hoverEnabled = store.bool(forKey: "hover")
        hoverBounce = store.bool(forKey: "hoverBounce")
        hoverTabs = store.bool(forKey: "hoverTabs")
        cornerControls = store.bool(forKey: "cornerControls")
        cornerShortcutTab = store.integer(forKey: "cornerShortcutTab")
        openDelay = store.double(forKey: "openDelay")
        closeDelay = store.double(forKey: "closeDelay")
        animationSpeed = store.double(forKey: "animation")
        reduceMotion = store.bool(forKey: "reduceMotion")
        accent = store.string(forKey: "accent") ?? "Mint"
        focusMinutes = max(1, store.integer(forKey: "focusMinutes"))
        sound = store.bool(forKey: "sound")
        rememberFiles = store.bool(forKey: "rememberFiles")
        clipboardHistory = store.bool(forKey: "clipboardHistory")
        clipboardPaste = store.bool(forKey: "clipboardPaste")
        downloadsAutoShelf = store.bool(forKey: "downloadsAutoShelf")
        let savedShortcut = store.string(forKey: "globalShortcut") ?? GlobalShortcutSpec.off.rawValue
        globalShortcut = GlobalShortcutSpec(rawValue: savedShortcut)?.rawValue ?? GlobalShortcutSpec.off.rawValue
        showBattery = store.bool(forKey: "showBattery")
        showBluetoothBattery = store.bool(forKey: "showBluetoothBattery")
        showCPU = store.bool(forKey: "showCPU")
        showGPU = store.bool(forKey: "showGPU")
        showRAM = store.bool(forKey: "showRAM")
        showFanSpeed = store.bool(forKey: "showFanSpeed")
        showNetwork = store.bool(forKey: "showNetwork")
        showTemp = store.bool(forKey: "showTemp")
        preferredPlayer = store.string(forKey: "preferredPlayer") ?? "Automatic"
        screenID = store.string(forKey: "screenID") ?? "auto"
        islandsOnEveryDisplay = store.bool(forKey: "islandsOnEveryDisplay")
        systemHUD = store.bool(forKey: "systemHUD")
        updateCheck = store.bool(forKey: "updateCheck")
        hudBrightness = store.bool(forKey: "hudBrightness")
        launchAtLogin = store.bool(forKey: "launchAtLogin")
        showMenuBarIcon = store.bool(forKey: "showMenuBarIcon")
        artworkAdaptiveTint = store.bool(forKey: "artworkAdaptiveTint")
        accessibilityGrantedBefore = store.bool(forKey: "accessibilityGrantedBefore")
        hasOnboarded = store.bool(forKey: "hasOnboarded")
        lastWhatsNewVersion = store.string(forKey: "lastWhatsNewVersion") ?? ""
    }
    var color: Color { theme.primary }
    var theme: AccentTheme { AccentTheme.named(accent) }
    var allowsShimmer: Bool { !reduceMotion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var motionDuration: Double { reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : animationSpeed }
    var closingDelay: Double { instantClose ? 0 : closeDelay }
    func transitionDuration(expanding: Bool) -> Double { !expanding && instantClose ? 0 : motionDuration }
    func updatePreset(_ index: Int, name: String? = nil, minutes: Int? = nil) {
        guard focusPresets.indices.contains(index) else { return }
        var updated = focusPresets
        if let name { updated[index].name = String(name.prefix(18)) }
        if let minutes { updated[index].minutes = min(180, max(1, minutes)) }
        focusPresets = updated
    }
    func save() {
        store.set(activityCards, forKey: "activityCards")
        store.set(hoverPreview, forKey: "hoverPreview")
        store.set(hoverBounce, forKey: "hoverBounce")
        store.set(clipboardPaste, forKey: "clipboardPaste")
        store.set(downloadsAutoShelf, forKey: "downloadsAutoShelf")
        store.set(globalShortcut, forKey: "globalShortcut")
        store.set(cornerControls, forKey: "cornerControls")
        store.set(previewWidth, forKey: "previewWidth"); store.set(fullWidth, forKey: "fullWidth")
        store.set(controlOrder, forKey: "controlOrder"); store.set(hiddenControls, forKey: "hiddenControls")
        store.set(visibleTabs, forKey: "visibleTabs"); store.set(tabOrder, forKey: "tabOrder"); store.set(shortcutName, forKey: "shortcutName")
        store.set(beatReactive, forKey: "beatReactive")
        store.set(compactActivity, forKey: "compactActivity")
        store.set(calendarCompact, forKey: "calendarCompact")
        store.set(calendarAlerts, forKey: "calendarAlerts")
        store.set(calendarLeadMinutes, forKey: "calendarLeadMinutes")
        store.set(hiddenCalendarIDs, forKey: "hiddenCalendarIDs")
        store.set(weatherUnit, forKey: "weatherUnit")
        store.set(weatherCompact, forKey: "weatherCompact")
        if let data = try? JSONEncoder().encode(weatherCity) { store.set(data, forKey: "weatherCity") }
        if let data = try? JSONEncoder().encode(savedWeatherCities) { store.set(data, forKey: "savedWeatherCities") }
        store.set(instantClose, forKey: "instantClose")
        store.set(visualizerStyle, forKey: "visualizerStyle")
        if let data = try? JSONEncoder().encode(focusPresets) { store.set(data, forKey: "focusPresets") }
        let values: [String: Any] = ["hapticsEnabled": hapticsEnabled, "hapticExpansion": hapticExpansion, "hapticControls": hapticControls, "hapticVolume": hapticVolume, "scrollVolume": scrollVolume, "swipeTracks": swipeTracks, "compactGestures": compactGestures, "reverseVolume": reverseVolume, "reverseTracks": reverseTracks, "gestureSensitivity": gestureSensitivity, "hapticStyle": hapticStyle, "hover": hoverEnabled, "hoverTabs": hoverTabs, "openDelay": openDelay, "closeDelay": closeDelay, "animation": animationSpeed, "reduceMotion": reduceMotion, "accent": accent, "focusMinutes": focusMinutes, "sound": sound, "rememberFiles": rememberFiles, "clipboardHistory": clipboardHistory, "showBattery": showBattery, "showBluetoothBattery": showBluetoothBattery, "showCPU": showCPU, "showGPU": showGPU, "showRAM": showRAM, "showFanSpeed": showFanSpeed, "showNetwork": showNetwork, "showTemp": showTemp, "preferredPlayer": preferredPlayer, "screenID": screenID, "islandsOnEveryDisplay": islandsOnEveryDisplay, "systemHUD": systemHUD, "updateCheck": updateCheck, "hudBrightness": hudBrightness, "launchAtLogin": launchAtLogin, "showMenuBarIcon": showMenuBarIcon, "artworkAdaptiveTint": artworkAdaptiveTint, "accessibilityGrantedBefore": accessibilityGrantedBefore, "cornerShortcutTab": cornerShortcutTab, "hasOnboarded": hasOnboarded, "lastWhatsNewVersion": lastWhatsNewVersion]
        for (key, value) in values { store.set(value, forKey: key) }
        onChange?()
    }
}

final class IslandState: ObservableObject {
    let prefs: Preferences
    @Published var presentation: IslandPresentation = .compact {
        didSet {
            if presentation != .compact { compactBounced = false }
            if presentation != .preview { cancelExpandHover() }
            if presentation != .full { showingSections = false }
            if !transitioning && widthPresentation != presentation {
                widthPresentation = presentation
            }
            // A watched window is only ever seen inside the panel or its hover preview, so the
            // stream keeps its full frame rate exactly while one of those is on screen.
            screenWatcher.setPanelVisible(presentation != .compact)
            if presentation != .compact {
                // Opening the panel is the moment its numbers are read, so neither sample is
                // allowed to be a beat old.
                lastTelemetrySample = .distantPast
                lastBluetoothPoll = .distantPast
            }
        }
    }
    @Published var widthPresentation: IslandPresentation = .compact
    @Published var compactBounced = false
    @Published var transitioning = false
    var expanded: Bool {
        get { presentation != .compact }
        set { presentation = newValue ? .full : .compact }
    }
    @Published var contentVisible = false
    @Published var pinned = false
    @Published var interacting = false
    @Published var dropTarget = false
    @Published var airDropTarget = false
    @Published var compactWidth: CGFloat = 192
    @Published var nativeNotchWidth: CGFloat = 192
    var showsCalendarActivity: Bool { prefs.calendarCompact && nextEvent != nil && !calendarBadge.isEmpty }
    var showsWeatherActivity: Bool {
        prefs.weatherCompact && weather != nil && !showsCalendarActivity && awakeUntil == nil
    }
    /// Something is turned down in the Mixer. It earns a wing only when nothing
    /// louder is asking for one.
    var showsMixerActivity: Bool {
        prefs.compactActivity && mixer.hasLevels
    }
    /// A transfer is in flight. The wing shows the leading one's percentage, so
    /// the notch answers "how long?" without opening anything.
    var showsDownloadsActivity: Bool {
        prefs.compactActivity && !downloads.isEmpty
    }
    var leadDownload: DownloadItem? { downloads.first }
    /// Everything the collapsed notch decides from, in one value. The order itself lives in
    /// `CompactWings`, not here: a section's rank is a row in that table.
    var compactContext: CompactWings.Context {
        CompactWings.Context(
            playing: playing,
            session: session.hasActivity,
            awake: awakeUntil != nil,
            urgentCalendar: calendarUrgent,
            calendar: showsCalendarActivity,
            weather: showsWeatherActivity,
            mixer: showsMixerActivity,
            downloads: showsDownloadsActivity,
            fallback: IslandTab(rawValue: defaultTab) ?? .music)
    }
    var showsCompactActivity: Bool {
        prefs.compactActivity && CompactWings.showsActivity(compactContext)
    }
    var idleTab: Int { CompactWings.idlePick(in: compactContext).tab.rawValue }
    var weatherSymbol: String {
        guard let weather else { return "cloud.sun.fill" }
        return WeatherCode.symbol(weather.current.code, isDay: weather.current.isDay)
    }
    var weatherTemperatureText: String {
        guard let weather else { return "" }
        let unit = WeatherUnit(rawValue: prefs.weatherUnit) ?? .celsius
        return WeatherPlanner.temperature(weather.current.temperature, unit: unit)
    }
    var compactPrimary: CompactWings.Pick { CompactWings.pick(for: .leading, in: compactContext) }
    var compactSecondary: CompactWings.Pick { CompactWings.pick(for: .trailing, in: compactContext) }
    var compactPrimaryTab: Int { compactPrimary.tab.rawValue }
    var compactSecondaryTab: Int { compactSecondary.tab.rawValue }
    /// The spoken name of a wing, taken from the same decision its click obeys. The two used
    /// to be written out by hand beside each button, and had drifted: a Mixer or Downloads
    /// wing announced "Open Island".
    func compactLabel(_ pick: CompactWings.Pick) -> String {
        switch pick.signal {
        case .playing: return "Open music activity"
        case .session: return "Open focus activity, \(clock)"
        case .urgentCalendar, .calendar:
            return calendarBadge.isEmpty ? "Open calendar activity" : "Open calendar, next event \(calendarBadge)"
        case .weather: return "Open weather, \(weatherTemperatureText)"
        case .mixer: return "Open mixer activity"
        case .downloads: return "Open downloads activity"
        case nil: return "Open Island"
        }
    }
    var calendarUrgent: Bool {
        guard prefs.calendarCompact, let event = nextEvent else { return false }
        return CalendarPlanner.isSoon(event, now: Date(), within: 5 * 60)
    }
    var hasVisibleCalendar: Bool {
        !calendarInfo.isEmpty && calendarInfo.contains { !prefs.hiddenCalendarIDs.contains($0.id) }
    }
    var wingWidth: CGFloat { session.hasActivity ? 52 : 36 }
    /// The strip is exactly the tabs Settings → Layout leaves visible. A section
    /// opened from the gallery is never slotted in beside them.
    var displayTabs: [Int] {
        prefs.tabOrder.filter(prefs.visibleTabs.contains)
    }
    /// A section outside the strip has no strip: the page takes its room instead.
    var showsTabStrip: Bool {
        !showingSections && displayTabs.contains(tab)
    }
    /// The section a fresh panel shows: the first one the strip keeps visible,
    /// so the panel never opens on a section with no strip beneath it.
    var defaultTab: Int {
        displayTabs.first ?? IslandTab.focus.rawValue
    }
    /// Quitting and closing both return the panel to how it starts, rather than
    /// reopening on whichever section the gallery was last used to reach.
    func resetToDefaultTab() {
        showingSections = false
        hoveredMixerApp = nil
        showingAwakeMenu = false
        showingOutputMenu = false
        showingTelemetryMenu = false
        cameraMirror.stop()
        tabBeforeShortcut = nil
        if tab != defaultTab { tab = defaultTab }
    }
    /// The section gallery lists every tab in the user's order. Hiding a tab in
    /// Settings → Layout governs the strip only, never the gallery.
    var sectionGalleryTabs: [Int] {
        prefs.tabOrder.filter { IslandTab(rawValue: $0) != nil }
    }
    @Published var hasNotch = false
    @Published var topInset: CGFloat = 34
    @Published var settingsSection = "General"
    var lastHaptic = Date.distantPast
    var lastMixerScan = Date.distantPast
    var lastTelemetrySample = Date.distantPast
    var lastBluetoothPoll = Date.distantPast
    @Published var gestureHint = ""
    var gestureHintWork: DispatchWorkItem?
    /// Seeded by `ISLAND_SECTION` so render harnesses can open a section
    /// without hunting for a tile; never set in normal launches.
    @Published var tab = 0
    /// The section gallery the top-left corner control opens.
    @Published var showingSections = false
    /// Per-app volume. Only apps dragged below 100% are ever tapped.
    let mixer: AppVolumeMixer
    /// Files browsers are still writing into ~/Downloads.
    private let transfers = DownloadsWatcher()
    @Published var downloads: [DownloadItem] = []
    @Published var completedDownloads: [CompletedDownload] = []
    private var transferSink: AnyCancellable?
    private var completedTransferSink: AnyCancellable?
    private var watcherSink: AnyCancellable?
    private var mirrorSink: AnyCancellable?
    private var telemetrySink: AnyCancellable?
    private var focusAudioSink: AnyCancellable?
    let focusAudio = FocusSoundscapeManager()
    @Published var hoveredTab: Int?
    /// The mixer row under the pointer. The wheel trims that row; with the
    /// pointer between rows it scrolls the list instead.
    @Published var hoveredMixerApp: String?
    /// Where a section shortcut returns to when it is pressed a second time.
    private var tabBeforeShortcut: Int?
    var tabHoverWork: DispatchWorkItem?
    @Published var hoveredExpand = false
    var expandHoverWork: DispatchWorkItem?
    static let hoverDwell = 0.16
    var mediaObservers: [NSObjectProtocol] = []
    var powerSource: CFRunLoopSource?
    var pendingMediaRefresh = false
    var pendingMediaCommands: [PendingMediaCommand] = []
    var mediaConnected = false
    var mediaRevision = 0
    @Published var battery = 100
    @Published var charging = false
    @Published var hasBattery = false
    @Published var volume = 50.0
    @Published var muted = false
    @Published var volumeAvailable = false
    @Published var session = FocusSession()
    @Published var calendarEvents: [CalendarEventSnapshot] = []
    @Published var calendarInfo: [CalendarInfo] = []
    @Published var visibleCalendarEvents: [CalendarEventSnapshot] = []
    @Published var upcomingEvents: [CalendarEventSnapshot] = []
    @Published var calendarScope: CalendarAgendaScope = .upcoming
    @Published var calendarAccess: CalendarAccess = .notDetermined
    @Published var nextEvent: CalendarEventSnapshot?
    @Published var peekEvent: CalendarEventSnapshot?
    @Published var calendarBadge = ""
    var alertedEvents = Set<String>()
    @Published var weather: WeatherSnapshot?
    @Published var weatherStatus: WeatherStatus = .idle
    @Published var weatherQuery = ""
    @Published var weatherResults: [WeatherCity] = []
    @Published var weatherSearching = false
    @Published var weatherError = ""
    let weatherClient = WeatherClient()
    @Published var reminders: [ReminderSnapshot] = []
    @Published var reminderAccess: ReminderAccess = .notDetermined
    @Published var reminderError = ""
    @Published var pinnedFocusReminderID: String?
    @Published var searchFocusRevision = 0
    let reminderStore = ReminderStore()
    @Published var files: [URL] = []
    @Published var shelfSelection = Set<URL>()
    var shelfAnchor: URL?
    var shelfBookmarks: [String: Data] = [:]
    var noticeWork: DispatchWorkItem?
    var onShelfPreview: (([URL]) -> Void)?
    /// One image from the clipboard history, opened in the same preview window the
    /// Shelf and Downloads use. Kept apart from `onShelfPreview` so the window title
    /// can say what is being looked at without changing the Shelf's call.
    var onPreviewImage: ((URL) -> Void)?
    var onShelfFocus: (() -> Void)?
    var onTextInputFocus: (() -> Void)?
    @Published var notice = ""
    @Published var player = ""
    @Published var track = "Ready when you are"
    @Published var artist = "Open Music or Spotify to connect"
    @Published var playing = false
    @Published var favorite: Bool?
    @Published var favoritePending = false
    @Published var playback = PlaybackTiming()
    @Published var mediaSubmode: MediaSubmode = .standard
    @Published var upcomingQueue: [MediaQueueTrack] = []
    @Published var playlistName = ""
    @Published var currentLyrics: [LyricLine] = []
    @Published var lyricsLoading = false
    @Published var queueLoading = false
    var lyricsCache: [String: [LyricLine]] = [:]
    var mediaTrackID = ""
    @Published var album = ""
    @Published var artwork: NSImage? {
        didSet { updateArtworkTint() }
    }
    @Published var artworkTint: Color?
    @Published var playerIcon: NSImage?
    var artworkKey = ""
    var artworkBusy = false
    var artworkAttempts = 0
    var artworkRetryAfter = Date.distantPast
    @Published var mediaError = false
    var weatherRevision = 0
    @Published var awakeUntil: Date?
    @Published var awakeMinutes = 0
    @Published var awakeIndefinite = false
    @Published var awakeTargetMinutes: Int?
    @Published var showingAwakeMenu = false
    @Published var showingOutputMenu = false
    @Published var showingTelemetryMenu = false
    @Published var completed = 0
    @Published var focusDailyStats = FocusDailyStats.current(from: nil)
    var onActivity: ((ActivityCard) -> Void)?
    var onHUD: ((HUDKind) -> Void)?
    var onExpand: (() -> Void)?
    var onSettings: (() -> Void)?
    var onCollapse: (() -> Void)?
    var onPreview: (() -> Void)?
    var onAutoPeek: ((TimeInterval) -> Void)?
    var polls = 0
    var mediaBusy = false
    var nativeProbeAt: Date?
    var nativeProbePlaying = false
    var lastVolumeWrite = Date.distantPast
    var fileIcons: [URL: NSImage] = [:]
    var batteryWatch = BatteryWatch()
    var spikeWatch = SystemSpikeWatch()
    var autoPeekedMeetings = Set<String>()
    let spectrum = AudioSpectrum()
    let audioOutputs = AudioOutputs()
    let bluetooth = BluetoothMonitor()
    let telemetry = SystemTelemetry()
    @Published var bluetoothDevices: [BluetoothDevice] = []
    var peripheralBatteries: [BluetoothDevice] {
        bluetoothDevices.filter { $0.battery != nil }
    }
    @Published var cpuPercent: Int = 0
    @Published var cpuTempC: Int = 0
    @Published var gpuPercent: Int = 0
    @Published var gpuTempC: Int = 0
    @Published var gpuMemorySummary: String = ""
    @Published var memoryPercent: Int = 0
    @Published var memorySummary: String = ""
    @Published var fanRPM: Int = 0
    @Published var fanPercent: Int = 0
    @Published var fanSummary: String = ""
    @Published var hasFans: Bool = false
    @Published var netDownBytesPerSec: UInt64 = 0
    @Published var netUpBytesPerSec: UInt64 = 0
    @Published var netDownText: String = "0 KB/s"
    @Published var netUpText: String = "0 KB/s"
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 24)
    @Published var gpuHistory: [Double] = Array(repeating: 0, count: 24)
    @Published var netHistory: [Double] = Array(repeating: 0, count: 24)
    let clipboard = ClipboardStore()
    let screenshots = ScreenshotStore()
    let screenWatcher = ScreenWatchManager()
    let cameraMirror = CameraMirrorManager()
    let calendar = CalendarStore()
    var browserPlayback: FirefoxPlayback?
    let mediaBridge = MediaBridge()
    let awakeService = AwakeService()
    var activePlayers: [String] {
        let ids = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        return [("Spotify", "com.spotify.client"), ("Music", "com.apple.Music")].filter { ids.contains($0.1) }.map { $0.0 }
    }
    init(prefs: Preferences) {
        self.prefs = prefs
        mixer = AppVolumeMixer(store: prefs.store)
        transfers.start()
        transferSink = transfers.$items.receive(on: RunLoop.main).sink { [weak self] list in
            guard let self, self.downloads != list else { return }
            self.downloads = list
        }
        completedTransferSink = transfers.$completed.receive(on: RunLoop.main).sink { [weak self] list in
            guard let self, self.completedDownloads != list else { return }
            self.completedDownloads = list
        }
        watcherSink = screenWatcher.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        mirrorSink = cameraMirror.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        telemetrySink = telemetry.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self else { return }
            self.syncTelemetryFields()
        }
        focusAudioSink = focusAudio.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        syncTelemetryFields()
        transfers.onComplete = { [weak self] finished in
            guard let self else { return }
            if self.prefs.downloadsAutoShelf {
                self.addFiles([finished.url])
            }
            self.emitActivity(ActivityCard(kind: .download,
                                           title: "Download complete",
                                           detail: "\(finished.name) · \(DownloadRules.bytesText(finished.bytes))",
                                           url: finished.url))
        }
        audioOutputs.onChange = { [weak self] in
            guard let self else { return }
            if let output = self.audioOutputs.selected {
                let bluetoothRoute = output.isBluetooth || self.audioOutputs.previous?.isBluetooth == true
                if OutputAnnouncement.shouldEmitCard(bluetoothRoute: bluetoothRoute, hudEnabled: self.prefs.systemHUD) {
                    let btBattery = self.peripheralBatteries.first(where: {
                        output.name.localizedCaseInsensitiveContains($0.name) || $0.name.localizedCaseInsensitiveContains(output.name)
                    })?.battery
                    let detailText = btBattery.map { "\(output.name) · \($0)" } ?? output.name
                    self.emitActivity(ActivityCard(kind: .output,
                                                   title: "Sound output changed",
                                                   detail: detailText,
                                                   customSymbol: output.symbol,
                                                   actionLabel: "Mixer"))
                }
            }
            self.refreshVolume(force: true)
            self.bluetooth.refresh()
            self.spectrum.retry(); self.syncAudio()
        }
        tab = defaultTab
        // A render harness may ask for a section outright; nothing else reads this.
        if let raw = ProcessInfo.processInfo.environment["ISLAND_SECTION"], let section = Int(raw) {
            tab = section
        }
        completed = prefs.store.integer(forKey: "completed")
        if let rawStats = prefs.store.data(forKey: "focusDailyStats"),
           let decoded = try? JSONDecoder().decode(FocusDailyStats.self, from: rawStats) {
            focusDailyStats = FocusDailyStats.current(from: decoded)
        } else {
            focusDailyStats = FocusDailyStats.current(from: nil)
        }
        calendar.onChange = { [weak self] in
            guard let self else { return }
            if self.calendarEvents != self.calendar.events { self.calendarEvents = self.calendar.events }
            if self.calendarInfo != self.calendar.calendars { self.calendarInfo = self.calendar.calendars }
            if self.calendarAccess != self.calendar.access { self.calendarAccess = self.calendar.access }
            self.applyCalendarDefaultsIfNeeded()
            self.refreshCalendar()
        }
        calendarEvents = calendar.events
        calendarInfo = calendar.calendars
        calendarAccess = calendar.access
        applyCalendarDefaultsIfNeeded()
        refreshCalendar()
        bluetooth.onChange = { [weak self] changes in
            guard let self, self.prefs.systemHUD else { return }
            for change in changes {
                switch change {
                case .connected(let device):
                    self.showHUD(.message(title: device.name, detail: device.detail, symbol: device.symbol))
                case .disconnected(let device):
                    self.showHUD(.message(title: device.name, detail: "Disconnected", symbol: device.symbol))
                }
            }
        }
        bluetooth.onDevicesChanged = { [weak self] devices in
            self?.bluetoothDevices = devices
        }
        syncBluetoothMonitoring()
        clipboard.setRecording(prefs.clipboardHistory)
        if let data = prefs.store.data(forKey: "weatherCache"),
           let cached = try? JSONDecoder().decode(WeatherSnapshot.self, from: data) {
            weather = cached
            weatherStatus = .ready(cached.fetchedAt)
        }
        weatherQuery = prefs.weatherCity.name
        #if !ISLAND_LAYOUT_TESTS
        refreshWeather()
        #endif
        reminderStore.onChange = { [weak self] in
            guard let self else { return }
            if self.reminders != self.reminderStore.reminders { self.reminders = self.reminderStore.reminders }
            if self.reminderAccess != self.reminderStore.access { self.reminderAccess = self.reminderStore.access }
            if self.reminderError != self.reminderStore.error { self.reminderError = self.reminderStore.error }
        }
        reminders = reminderStore.reminders
        reminderAccess = reminderStore.access
        reminderError = reminderStore.error
        pinnedFocusReminderID = prefs.store.string(forKey: "pinnedFocusReminderID")
        if let data = prefs.store.data(forKey: "focusSession"), let saved = try? JSONDecoder().decode(FocusSession.self, from: data) { session = saved; _ = session.tick(now: Date()) }
        else { session.reset(minutes: prefs.focusMinutes) }
        if let savedBookmarks = prefs.store.dictionary(forKey: "shelfBookmarks") as? [String: Data] {
            shelfBookmarks = savedBookmarks
        }
        if prefs.rememberFiles {
            // The list is newest-first. A shelf written by an older build is oldest-first, so it
            // is turned over once and the fact that it has been is remembered, rather than
            // reversing the order every time the app starts. `saveShelf` records that fact, which
            // is also what stops an older build's order from being adopted twice.
            let saved = prefs.store.stringArray(forKey: "shelf") ?? []
            let readsNewestFirst = prefs.store.bool(forKey: "shelfNewestFirstV1")
            files = ShelfRules.urls(from: readsNewestFirst ? saved : ShelfRules.adoptingNewestFirst(saved))
            if !readsNewestFirst { saveShelf() }
        }
        refreshBattery(); refreshVolume()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<IslandState>.fromOpaque(context).takeUnretainedValue().refreshBattery()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        for name in ["com.apple.Music.playerInfo", "com.apple.iTunes.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            let token = DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                guard let self, self.mediaConnected else { return }
                self.mediaRevision += 1
                self.nativeProbeAt = nil
                self.requestMediaRefresh()
            }
            mediaObservers.append(token)
        }
    }
    var clock: String { String(format: "%02d:%02d", session.remaining / 60, session.remaining % 60) }
    func syncAudio() {
        spectrum.update(player: player, playing: playing,
                        enabled: prefs.beatReactive && prefs.visualizerStyle != "Off" && !prefs.reduceMotion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    func syncBluetoothMonitoring() {
        if prefs.systemHUD || prefs.showBattery || prefs.showBluetoothBattery { bluetooth.start() }
        else { bluetooth.stop() }
    }
    /// The clock's Bluetooth beat. The profile sweep launches `system_profiler`, so a panel that
    /// cannot show a device asks for it a tenth as often as one that can.
    func tickBluetooth() {
        let now = Date()
        guard now.timeIntervalSince(lastBluetoothPoll) >= BluetoothPollPlan.interval(presentation: presentation) else { return }
        lastBluetoothPoll = now
        bluetooth.pollIfRunning()
    }
    func syncTelemetryFields() {
        if cpuPercent != telemetry.cpuPercent { cpuPercent = telemetry.cpuPercent }
        if cpuTempC != telemetry.cpuTempC { cpuTempC = telemetry.cpuTempC }
        if gpuPercent != telemetry.gpuPercent { gpuPercent = telemetry.gpuPercent }
        if gpuTempC != telemetry.gpuTempC { gpuTempC = telemetry.gpuTempC }
        if gpuMemorySummary != telemetry.gpuMemorySummary { gpuMemorySummary = telemetry.gpuMemorySummary }
        if memoryPercent != telemetry.memoryPercent { memoryPercent = telemetry.memoryPercent }
        if memorySummary != telemetry.memorySummary { memorySummary = telemetry.memorySummary }
        if fanRPM != telemetry.fanRPM { fanRPM = telemetry.fanRPM }
        if fanPercent != telemetry.fanPercent { fanPercent = telemetry.fanPercent }
        if fanSummary != telemetry.fanSummary { fanSummary = telemetry.fanSummary }
        if hasFans != telemetry.hasFans { hasFans = telemetry.hasFans }
        if netDownBytesPerSec != telemetry.netDownBytesPerSec { netDownBytesPerSec = telemetry.netDownBytesPerSec }
        if netUpBytesPerSec != telemetry.netUpBytesPerSec { netUpBytesPerSec = telemetry.netUpBytesPerSec }
        if netDownText != telemetry.netDownText { netDownText = telemetry.netDownText }
        if netUpText != telemetry.netUpText { netUpText = telemetry.netUpText }
        if cpuHistory != telemetry.cpuHistory { cpuHistory = telemetry.cpuHistory }
        if gpuHistory != telemetry.gpuHistory { gpuHistory = telemetry.gpuHistory }
        if netHistory != telemetry.netHistory { netHistory = telemetry.netHistory }
    }
    func tick() {
        let now = Date()
        // Sampling the whole machine at the clock's own beat with the panel shut was the app's
        // largest idle cost: the per-app sweep walks every process and only the System section
        // draws it. `TelemetryCadence` decides how much of that a closed panel is owed.
        if now.timeIntervalSince(lastTelemetrySample) >= TelemetryCadence.interval(presentation: presentation) {
            lastTelemetrySample = now
            telemetry.setDetailWanted(TelemetryCadence.detailWanted(presentation: presentation,
                                                                    tab: tab,
                                                                    telemetryMenu: showingTelemetryMenu))
            telemetry.refreshCPU()
            syncTelemetryFields()
        }
        // A saved app level has to keep applying when its app starts playing again,
        // even if the Mixer section is not open. Scanned at most every two seconds.
        if tab == IslandTab.mixer.rawValue || mixer.hasLevels,
           now.timeIntervalSince(lastMixerScan) >= 2 {
            lastMixerScan = now
            mixer.refresh()
        }
        if player == "Firefox" { syncAudio() }
        if session.running {
            if session.tick(now: now) {
                focusAudio.syncWithTimer(running: session.running, isBreak: session.isBreak)
                if session.isBreak {
                    if prefs.sound { NSSound.beep() }
                    notice = "Break complete. Ready to focus."
                    emitActivity(ActivityCard(kind: .timer, title: "Break complete", detail: "Ready for another focus session"))
                } else {
                    completed += 1
                    prefs.store.set(completed, forKey: "completed")
                    let finishedMinutes = max(1, session.duration / 60)
                    focusDailyStats = focusDailyStats.recordingSession(minutes: finishedMinutes, now: now)
                    if let data = try? JSONEncoder().encode(focusDailyStats) {
                        prefs.store.set(data, forKey: "focusDailyStats")
                    }
                    if prefs.sound { NSSound.beep() }
                    notice = "Session complete. Time for a break."
                    emitActivity(ActivityCard(kind: .timer,
                                              title: "Focus complete (\(finishedMinutes)m)",
                                              detail: "\(focusDailyStats.sessions) today · \(focusDailyStats.minutes)m focused",
                                              actionLabel: "Break"))
                }
            }
            persistTimer()
        }
        let topAppLabel = telemetry.topCPUApps.first.map { "\($0.name) (\($0.value))" }
        if let spike = spikeWatch.update(cpuPercent: cpuPercent, tempC: cpuTempC, topApp: topAppLabel, now: now) {
            switch spike {
            case .highCPU(let pct, let topApp):
                emitActivity(ActivityCard(kind: .system,
                                          title: "High CPU load · \(pct)%",
                                          detail: topApp ?? "Sustained processor activity",
                                          customSymbol: "cpu.fill",
                                          actionLabel: "Inspect"))
            case .highTemp(let deg, let topApp):
                emitActivity(ActivityCard(kind: .system,
                                          title: "SoC running warm · \(deg)°C",
                                          detail: topApp ?? "Sustained thermal load",
                                          customSymbol: "thermometer.high",
                                          actionLabel: "Inspect"))
            }
        }
        if let end = awakeUntil, !awakeIndefinite {
            awakeMinutes = max(0, Int(ceil(end.timeIntervalSinceNow / 60)))
            if now >= end { stopAwake() }
        }
        refreshCalendar(now: now)
        polls += 1
        if polls % 2 == 0, expanded { refreshVolume() }
        // A once-a-day check; checkForUpdates itself decides whether it is due.
        if polls % 60 == 0 { checkForUpdates() }
        if MediaRefreshPlan.shouldRefresh(poll: polls, presentation: presentation,
                                          tab: tab, player: player) {
            requestMediaRefresh()
        }
        if polls % 30 == 0 { refreshBattery(); calendar.refresh() }
        if prefs.calendarAlerts, calendarAccess == .granted,
           let event = CalendarPlanner.alert(upcomingEvents, now: now, alerted: alertedEvents,
                                             lead: TimeInterval(prefs.calendarLeadMinutes * 60)) {
            alertedEvents.insert(event.id)
            let url = CalendarPlanner.meetingURL(for: event)
            let detail = [url == nil ? nil : "Join", CalendarPlanner.timeText(event.start), event.calendarName]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            emitActivity(ActivityCard(kind: .calendar,
                                      title: "\(event.displayTitle) \(CalendarPlanner.relativeLabel(for: event, now: now))",
                                      detail: detail, url: url,
                                      calendarURL: CalendarLinker.url(for: event)))
        }
        // Smart 2-minute meeting auto-peek when a joinable video meeting is about to start
        if prefs.calendarCompact, calendarAccess == .granted,
           let next = nextEvent,
           !autoPeekedMeetings.contains(next.id),
           CalendarPlanner.meetingURL(for: next) != nil {
            let untilStart = next.start.timeIntervalSince(now)
            if untilStart > 0 && untilStart <= 120 {
                autoPeekedMeetings.insert(next.id)
                if presentation == .compact {
                    onAutoPeek?(5.0)
                }
            }
        }
    }
    /// Recomputes the three visible events and the compact badge without touching EventKit.
    func refreshCalendar(now: Date = Date()) {
        let hidden = Set(prefs.hiddenCalendarIDs)
        // Hide calendars the user turned off, then collapse the same invite arriving twice.
        let visible = CalendarPlanner.deduplicated(calendarEvents.filter { !hidden.contains($0.calendarID) })
        if visible != visibleCalendarEvents { visibleCalendarEvents = visible }
        let upcoming = CalendarPlanner.upcoming(visible, now: now)
        if upcoming != upcomingEvents { upcomingEvents = upcoming }
        let next = CalendarPlanner.focused(upcoming, now: now)
        if next != nextEvent { nextEvent = next }
        // The hover preview is on demand, so it can show the next event even when the always-on
        // notch countdown has not entered its one-hour window yet.
        let peek = upcoming.first
        if peek != peekEvent { peekEvent = peek }
        let badge = next.flatMap { CalendarPlanner.compactBadge(for: $0, now: now) } ?? ""
        if badge != calendarBadge { calendarBadge = badge }
        let live = Set(visible.map(\.id))
        if !alertedEvents.isSubset(of: live) { alertedEvents.formIntersection(live) }
    }
    /// Birthdays are noise in a three-row glance, so the first successful read hides them once.
    func applyCalendarDefaultsIfNeeded() {
        guard !prefs.store.bool(forKey: "calendarDefaultsV1"), !calendarInfo.isEmpty else { return }
        let birthdays = calendarInfo.filter(\.isBirthday).map(\.id)
        if !birthdays.isEmpty {
            let merged = Array(Set(prefs.hiddenCalendarIDs).union(birthdays)).sorted()
            if merged != prefs.hiddenCalendarIDs { prefs.hiddenCalendarIDs = merged }
        }
        prefs.store.set(true, forKey: "calendarDefaultsV1")
    }
    func persistTimer() { if let data = try? JSONEncoder().encode(session) { prefs.store.set(data, forKey: "focusSession") } }
    func toggleTimer() {
        feedback(.control)
        session.toggle(now: Date())
        focusAudio.syncWithTimer(running: session.running, isBreak: session.isBreak)
        notice = ""
        persistTimer()
    }
    func resetTimer(_ minutes: Int? = nil) {
        feedback(.control)
        let targetMinutes = minutes ?? prefs.focusMinutes
        let isBreakPreset = prefs.focusPresets.first(where: { $0.id == "break" })?.minutes == targetMinutes && minutes != nil
        session.reset(minutes: targetMinutes, isBreak: isBreakPreset)
        focusAudio.syncWithTimer(running: session.running, isBreak: session.isBreak)
        notice = ""
        persistTimer()
    }
    func startBreak(_ minutes: Int = 5) {
        feedback(.control)
        session.startBreak(minutes: minutes, now: Date())
        focusAudio.syncWithTimer(running: session.running, isBreak: session.isBreak)
        notice = ""
        persistTimer()
    }
    func adjustTimerMinutes(by delta: Int) {
        feedback(.control)
        session.adjustMinutes(by: delta, now: Date())
        notice = ""
        persistTimer()
    }
    var activeFocusReminder: ReminderSnapshot? {
        FocusTaskPlanner.resolvedTask(pinnedID: pinnedFocusReminderID, reminders: reminders, now: Date())
    }
    func cycleFocusTask() {
        let nextID = FocusTaskPlanner.cycledTaskID(currentID: activeFocusReminder?.id, reminders: reminders, now: Date())
        pinnedFocusReminderID = nextID
        if let nextID {
            prefs.store.set(nextID, forKey: "pinnedFocusReminderID")
        } else {
            prefs.store.removeObject(forKey: "pinnedFocusReminderID")
        }
    }
    func startFocusOnReminder(_ reminder: ReminderSnapshot) {
        feedback(.control)
        pinnedFocusReminderID = reminder.id
        prefs.store.set(reminder.id, forKey: "pinnedFocusReminderID")
        if session.isBreak || session.remaining == 0 {
            session.reset(minutes: prefs.focusMinutes, isBreak: false)
        }
        if !session.running {
            session.toggle(now: Date())
        }
        focusAudio.syncWithTimer(running: session.running, isBreak: session.isBreak)
        persistTimer()
        selectTab(IslandTab.focus.rawValue)
        showGestureHint("Focusing on “\(reminder.displayTitle)”")
    }
    func startFocusOnEvent(_ event: CalendarEventSnapshot) {
        let minutes = CalendarPlanner.focusMinutes(for: event, now: Date(), fallback: prefs.focusMinutes)
        feedback(.control)
        session.reset(minutes: minutes, isBreak: false)
        session.toggle(now: Date())
        focusAudio.syncWithTimer(running: session.running, isBreak: session.isBreak)
        persistTimer()
        selectTab(IslandTab.focus.rawValue)
        showGestureHint("Focusing for “\(event.displayTitle)” (\(minutes)m)")
    }
    func copyTextToPasteboard(_ text: String, hint: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        if clipboard.recording { clipboard.record(trimmed) }
        feedback(.control)
        showGestureHint(hint)
    }
    func copyNowPlayingTrack() {
        guard !player.isEmpty, !track.isEmpty, track != "Ready when you are", track != "Not Playing" else { return }
        let line = artist.isEmpty ? track : "\(track) — \(artist)"
        copyTextToPasteboard(line, hint: "Copied “\(line)”")
    }
    func copyAllLyrics() {
        let lines = currentLyrics.map(\.text).filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        copyTextToPasteboard(lines.joined(separator: "\n"), hint: "Copied \(lines.count) lyric lines")
    }
    func extractArchive(_ url: URL) {
        guard DownloadRules.isArchive(url), FileManager.default.fileExists(atPath: url.path) else {
            showGestureHint("Archive no longer on disk")
            return
        }
        feedback(.control)
        let folder = url.deletingLastPathComponent()
        let rawName = url.lastPathComponent
        let lower = rawName.lowercased()
        var stem = url.deletingPathExtension().lastPathComponent
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tar.xz") {
            stem = (stem as NSString).deletingPathExtension
        }
        var dest = folder.appendingPathComponent(stem, isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent("\(stem) \(counter)", isDirectory: true)
            counter += 1
        }
        let isZip = lower.hasSuffix(".zip")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                let proc = Process()
                if isZip {
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    proc.arguments = ["-x", "-k", url.path, dest.path]
                } else {
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                    proc.arguments = ["-xf", url.path, "-C", dest.path]
                }
                try proc.run()
                proc.waitUntilExit()
                let ok = proc.terminationStatus == 0
                DispatchQueue.main.async {
                    guard let self else { return }
                    if ok {
                        NSWorkspace.shared.activateFileViewerSelecting([dest])
                        self.showGestureHint("Extracted \(dest.lastPathComponent)")
                    } else {
                        try? FileManager.default.removeItem(at: dest)
                        self.showGestureHint("Could not extract \(url.lastPathComponent)")
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: dest)
                DispatchQueue.main.async {
                    self?.showGestureHint("Extraction failed")
                }
            }
        }
    }
    func trashCompletedDownload(_ item: CompletedDownload) {
        feedback(.control)
        NSWorkspace.shared.recycle([item.url]) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if error == nil {
                    self.removeCompletedDownload(item.id)
                    self.showGestureHint("Moved \(item.name) to Trash")
                } else {
                    self.showGestureHint("Could not move \(item.name) to Trash")
                }
            }
        }
    }
    private func resolveRunningApplications(for app: AppResourceUsage) -> [NSRunningApplication] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let candidates = NSWorkspace.shared.runningApplications.filter { running in
            guard running.processIdentifier != myPID, !running.isTerminated else { return false }
            if app.pid > 0 && running.processIdentifier == app.pid { return true }
            if let loc = running.localizedName, loc.caseInsensitiveCompare(app.name) == .orderedSame { return true }
            if let bundleName = running.bundleURL?.deletingPathExtension().lastPathComponent,
               bundleName.caseInsensitiveCompare(app.name) == .orderedSame { return true }
            if let execName = running.executableURL?.lastPathComponent,
               execName.caseInsensitiveCompare(app.name) == .orderedSame { return true }
            return false
        }
        return candidates.sorted { a, b in
            func rank(_ policy: NSApplication.ActivationPolicy) -> Int {
                switch policy {
                case .regular: return 0
                case .accessory: return 1
                case .prohibited: return 2
                @unknown default: return 3
                }
            }
            let ra = rank(a.activationPolicy)
            let rb = rank(b.activationPolicy)
            if ra != rb { return ra < rb }
            return a.processIdentifier < b.processIdentifier
        }
    }
    private func resolveRunningApplication(for app: AppResourceUsage) -> NSRunningApplication? {
        resolveRunningApplications(for: app).first
    }
    func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        }
    }
    func activateProcess(_ app: AppResourceUsage) {
        feedback(.control)
        if let running = resolveRunningApplication(for: app) {
            running.activate()
            showGestureHint("Activated \(app.name)")
        } else {
            openActivityMonitor()
        }
    }
    func revealProcess(_ app: AppResourceUsage) {
        feedback(.control)
        if let running = resolveRunningApplication(for: app), let bundleURL = running.bundleURL {
            NSWorkspace.shared.activateFileViewerSelecting([bundleURL])
        } else if app.pid > 0 {
            var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            if proc_pidpath(app.pid, &pathBuf, UInt32(MAXPATHLEN)) > 0 {
                let path = String(cString: pathBuf)
                if let range = path.range(of: ".app/") {
                    let bundlePath = String(path[..<range.upperBound].dropLast())
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: bundlePath)])
                    return
                }
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                return
            }
            openActivityMonitor()
        } else {
            openActivityMonitor()
        }
    }
    func quitProcess(_ app: AppResourceUsage, force: Bool = false) {
        feedback(.control)
        let myPID = ProcessInfo.processInfo.processIdentifier
        let protectedNames: Set<String> = ["island", "windowserver", "loginwindow", "launchd", "kernel_task"]
        if protectedNames.contains(app.name.lowercased()) || app.pid == myPID {
            showGestureHint("Cannot quit \(app.name)")
            return
        }

        let runningApps = resolveRunningApplications(for: app)
        var targetPIDs: [pid_t] = SystemTelemetry.pids(forAppName: app.name)
        if app.pid > 0 && !targetPIDs.contains(app.pid) {
            targetPIDs.insert(app.pid, at: 0)
        }
        for r in runningApps where r.processIdentifier > 0 && !targetPIDs.contains(r.processIdentifier) {
            targetPIDs.insert(r.processIdentifier, at: 0)
        }
        targetPIDs.removeAll { $0 <= 1 || $0 == myPID }

        var signalled = false
        if force {
            for r in runningApps {
                if r.forceTerminate() { signalled = true }
            }
            for pid in targetPIDs {
                if Darwin.kill(pid, SIGKILL) == 0 { signalled = true }
            }
        } else {
            let primaryApps = runningApps.filter { $0.activationPolicy == .regular }
            let appsToQuit = primaryApps.isEmpty ? runningApps : primaryApps
            for r in appsToQuit {
                if r.terminate() { signalled = true }
            }
            if !signalled {
                for pid in targetPIDs {
                    if Darwin.kill(pid, SIGTERM) == 0 { signalled = true }
                }
            }
        }

        if signalled {
            if force {
                telemetry.removeTerminatedApp(named: app.name)
                syncTelemetryFields()
            }
            showGestureHint("\(force ? "Force quit" : "Quit") \(app.name)")
        } else {
            showGestureHint("Could not \(force ? "force quit" : "quit") \(app.name)")
        }

        for delay in [0.25, 0.85] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.telemetry.refreshCPU(forceAppSample: true)
                self.syncTelemetryFields()
            }
        }
    }
    func copyDiagnostic(_ text: String, label: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        feedback(.control)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        if clipboard.recording { clipboard.record(trimmed) }
        showGestureHint(label)
    }
    func focusActiveTabInput() {
        searchFocusRevision &+= 1
        onTextInputFocus?()
    }
    func emitActivity(_ card: ActivityCard) { if prefs.activityCards { onActivity?(card) } }
    func showHUD(_ kind: HUDKind) { onHUD?(kind) }

    // MARK: - Updates

    enum UpdateStatus: Equatable {
        case idle
        case checking
        case current(String)
        case available(UpdateRules.Release)
        case failed
    }

    @Published var updateStatus: UpdateStatus = .idle
    /// One failed check must not turn into one request a second; the attempt is stamped whether
    /// it worked or not, and the next one is a day away.
    private var lastUpdateCheck: Date {
        get { Date(timeIntervalSince1970: prefs.store.double(forKey: "lastUpdateCheck")) }
        set { prefs.store.set(newValue.timeIntervalSince1970, forKey: "lastUpdateCheck") }
    }

    func checkForUpdates(force: Bool = false) {
        guard force || prefs.updateCheck else { return }
        guard updateStatus != .checking else { return }
        if !force, Date().timeIntervalSince(lastUpdateCheck) < 24 * 60 * 60 { return }
        lastUpdateCheck = Date()
        updateStatus = .checking
        UpdateCheck.request(current: AppInfo.version) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .current(let version): self.updateStatus = .current(version)
            case .available(let release): self.updateStatus = .available(release)
            case .failed: self.updateStatus = .failed
            }
        }
    }
    /// Applies one volume step the way the system would have, and reports it to the overlay.
    @discardableResult
    func stepVolume(up: Bool) -> Bool {
        // A read can fail while the output device is changing — AirPods connecting, an aggregate
        // device being built for the mixer — and nothing else re-reads it while the panel is
        // closed, which left the volume keys dead until Island was restarted.
        if !volumeAvailable { refreshVolume(force: true) }
        guard volumeAvailable else { return false }
        setVolume(HUDStep.step(volume, up: up))
        showHUD(.volume(volume, muted: muted))
        return true
    }
    /// Brightness is written straight to the panel; the model only mirrors what it just set.
    @discardableResult
    func stepBrightness(up: Bool) -> Bool {
        guard let current = SystemBrightness.value() else { return false }
        let next = HUDStep.step(current, up: up)
        guard SystemBrightness.set(next) else { return false }
        showHUD(.brightness(next))
        return true
    }
    @discardableResult
    func toggleMuteWithHUD() -> Bool {
        if !volumeAvailable { refreshVolume(force: true) }
        guard SystemAudio.mute(!muted) else { return false }
        muted.toggle(); feedback(.control)
        showHUD(.volume(volume, muted: muted))
        return true
    }
    func refreshBattery() {
        let wasConnected = charging, hadBattery = hasBattery
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any], let current = d[kIOPSCurrentCapacityKey] as? Int, let maximum = d[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            hasBattery = true; battery = current * 100 / maximum
            charging = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            for event in batteryWatch.update(battery: battery, charging: charging,
                                             hadBattery: hadBattery, wasCharging: wasConnected) {
                switch event {
                case .power(let percent, let charging):
                    if prefs.systemHUD {
                        showHUD(.battery(percent, charging: charging))
                    } else {
                        emitActivity(ActivityCard(kind: .power,
                                                  title: charging ? "Power connected" : "On battery",
                                                  detail: "\(percent)% charged"))
                    }
                case .low(let percent):
                    if prefs.systemHUD {
                        showHUD(.batteryLow(percent))
                    } else {
                        emitActivity(ActivityCard(kind: .power, title: "Battery low",
                                                  detail: "\(percent)% remaining · Plug in when you can"))
                    }
                }
            }
            return
        }
        hasBattery = false
    }
    func refreshVolume(force: Bool = false) {
        guard force || (Date().timeIntervalSince(lastVolumeWrite) > 1 && !interacting) else { return }
        if let (value, mute) = SystemAudio.read() { volume = value; muted = mute; volumeAvailable = true }
        else { volumeAvailable = false; muted = false }
    }
    func setVolume(_ value: Double) {
        let value = min(100, max(0, value))
        if Int(volume / 5) != Int(value / 5) { feedback(.volume) }
        volume = value; lastVolumeWrite = Date(); SystemAudio.write(value)
        if muted { if SystemAudio.mute(false) { muted = false } }
    }
    func toggleMute() {
        if SystemAudio.mute(!muted) { muted.toggle(); feedback(.control) }
        else { notice = "This output doesn’t support mute." }
    }
    func clearArtwork() {
        artwork = nil; artworkKey = ""; artworkAttempts = 0; album = ""; playback = PlaybackTiming(); mediaTrackID = ""; favorite = nil
    }
    private func updateArtworkTint() {
        guard let artwork,
              let cgImage = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            artworkTint = nil
            return
        }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            artworkTint = nil
            return
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        var samples: [(r: Double, g: Double, b: Double)] = []
        samples.reserveCapacity(side * side)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255.0
            guard a > 0.5 else { continue }
            samples.append((
                r: Double(pixels[i]) / 255.0,
                g: Double(pixels[i + 1]) / 255.0,
                b: Double(pixels[i + 2]) / 255.0
            ))
        }
        if let rgb = ArtworkPalette.vibrantRGB(samples: samples) {
            artworkTint = Color(red: rgb.r, green: rgb.g, blue: rgb.b)
        } else {
            artworkTint = nil
        }
    }
    func requestMediaRefresh() {
        if mediaBusy { pendingMediaRefresh = true }
        else { refreshMedia() }
    }
    func finishMediaRequest() {
        mediaBusy = false
        if !pendingMediaCommands.isEmpty {
            let pending = pendingMediaCommands.removeFirst()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.player == pending.player, pending.identity == nil || pending.identity == self.artworkKey { self.media(pending.command, optional: pending.optional, identity: pending.identity) }
                else { self.finishMediaRequest() }
            }
        } else if pendingMediaRefresh {
            pendingMediaRefresh = false
            DispatchQueue.main.async { [weak self] in self?.requestMediaRefresh() }
        }
    }
    func refreshMedia() {
        mediaConnected = true
        guard !mediaBusy else { return }
        let available = activePlayers
        let preferred = prefs.preferredPlayer
        // Keep a paused Firefox session selected (player == "Firefox") instead of handing over to a
        // running-but-idle native app, so pausing a YouTube video does not switch to Apple Music/Spotify.
        if let browser = FirefoxPlayback.latest(), preferred == "Firefox" || (preferred == "Automatic" && (browser.playing || player == "Firefox" || available.isEmpty)) {
            // A paused/stopped Firefox session is sticky, but yields to a native app that is
            // actively playing. Running-but-idle native apps never take over (c2bad3e behavior).
            if preferred == "Firefox" || browser.playing || available.isEmpty {
                showFirefox(browser); return
            }
            if !nativeProbePlaying {
                if let at = nativeProbeAt, Date() < at { showFirefox(browser); return }
                nativeProbeAt = Date().addingTimeInterval(3)
                mediaBusy = true
                let revision = mediaRevision
                mediaBridge.run(Self.nativePlayingProbe(players: available)) { result, success in
                    self.finishMediaRequest()
                    guard self.mediaRevision == revision else { self.requestMediaRefresh(); return }
                    self.nativeProbePlaying = success && result.trimmingCharacters(in: .whitespacesAndNewlines) == "playing"
                    if self.nativeProbePlaying { self.nativeProbeAt = nil; self.requestMediaRefresh() }
                }
                return
            }
            // A native app is actively playing: fall through and hand over to it.
        }
        browserPlayback = nil
        let name = available.contains(preferred) ? preferred : available.first ?? ""
        if player != name {
            clearArtwork(); mediaError = false; nativeProbePlaying = false
            playerIcon = NSWorkspace.shared.runningApplications.first(where: {
                $0.bundleIdentifier == (name == "Music" ? "com.apple.Music" : "com.spotify.client")
            })?.icon
        }
        player = name
        guard !name.isEmpty else {
            track = "Ready when you are"; artist = "Open Music or Spotify to connect"
            playing = false; mediaError = false; playerIcon = nil; clearArtwork(); return
        }
        guard !mediaError else { return }
        mediaBusy = true
        let revision = mediaRevision
        let identity = name == "Music" ? "persistent ID of currentItem" : "id of currentItem"
        mediaBridge.run("""
        tell application "\(name)"
            if player state is stopped then return "stopped"
            set currentItem to current track
            set songID to ""
            try
                set songID to \(identity)
            end try
            set songDuration to ""
            set songPosition to ""
            set shuffleState to ""
            set repeatState to ""
            set favoriteState to ""
            set artworkURLState to ""
            try
                set songDuration to (duration of currentItem) \(name == "Spotify" ? "/ 1000" : "")
                set songPosition to player position
            end try
            try
                set shuffleState to \(name == "Music" ? "shuffle enabled" : "shuffling") as text
            end try
            try
                set repeatState to \(name == "Music" ? "song repeat" : "repeating") as text
            end try
            \(name == "Music" ? "try\nset favoriteState to favorited of currentItem as text\nend try" : "try\nset artworkURLState to artwork url of currentItem as text\nend try")
            set sep to ASCII character 31
            return (name of currentItem) & sep & (artist of currentItem) & sep & (album of currentItem) & sep & (player state as text) & sep & songID & sep & (songDuration as text) & sep & (songPosition as text) & sep & shuffleState & sep & repeatState & sep & favoriteState & sep & artworkURLState
        end tell
        """) { result, success in
            self.finishMediaRequest()
            guard self.player == name else { return }
            if self.mediaRevision != revision { self.requestMediaRefresh(); return }
            self.mediaError = !success
            guard success, let snapshot = MediaSnapshot(result) else {
                self.track = success ? "Nothing playing" : "Player access unavailable"
                self.artist = success ? "Choose a track in \(name)" : "Allow Island in Privacy & Security → Automation"
                self.playing = false; self.nativeProbePlaying = false; self.clearArtwork(); return
            }
            self.track = snapshot.title; self.artist = snapshot.artist
            self.album = snapshot.album; self.playing = snapshot.playing
            self.nativeProbePlaying = snapshot.playing
            self.playback = snapshot.playback; self.mediaTrackID = snapshot.id; self.favorite = snapshot.favorite
            let key = name + MediaSnapshot.separator + snapshot.key
            if self.artworkKey != key {
                self.artwork = nil; self.artworkKey = key; self.artworkAttempts = 0
                self.artworkRetryAfter = .distantPast
                if self.mediaSubmode == .queue { self.refreshQueue() }
                self.refreshLyrics()
            }
            guard self.artwork == nil, !self.artworkBusy,
                  self.artworkAttempts < 2, Date() >= self.artworkRetryAfter else { return }
            if name == "Music" {
                self.artworkBusy = true; self.artworkAttempts += 1
                self.artworkRetryAfter = Date().addingTimeInterval(2)
                self.mediaBridge.musicArtwork(snapshot) { image in
                    self.artworkBusy = false
                    guard self.artworkKey == key, self.player == name else { return }
                    self.artwork = image
                }
            } else if name == "Spotify", let artworkURL = snapshot.artworkURL {
                self.artworkBusy = true; self.artworkAttempts += 1
                self.artworkRetryAfter = Date().addingTimeInterval(2)
                var request = URLRequest(url: artworkURL); request.timeoutInterval = 5
                URLSession.shared.dataTask(with: request) { [weak self = self] data, response, _ in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.artworkBusy = false
                        guard let data, data.count < 2_000_000,
                              (response as? HTTPURLResponse)?.statusCode == 200,
                              self.artworkKey == key, self.player == name else { return }
                        self.artwork = NSImage(data: data)
                    }
                }.resume()
            }
        }
    }
    func media(_ command: String, optional: Bool = false, identity: String? = nil) {
        guard !player.isEmpty else { return }
        if player == "Firefox" {
            if let action = ["playpause": "toggle", "next track": "next", "previous track": "previous"][command] { browserCommand(action) }
            return
        }
        if mediaBusy { pendingMediaCommands.append(PendingMediaCommand(player: player, command: command, optional: optional, identity: identity)); return }
        mediaBusy = true
        mediaBridge.run("tell application \"\(player)\"\n\(command)\nend tell") { _, success in
            self.finishMediaRequest()
            if optional && !success { self.showGestureHint("Control unavailable for this track"); self.requestMediaRefresh(); return }
            self.mediaError = !success
            if success { self.feedback(.control); self.requestMediaRefresh() } else { self.track = "Player access unavailable"; self.artist = "Check macOS Automation permissions" }
        }
    }
    func toggleClipboardHistory() {
        prefs.clipboardHistory.toggle()
        clipboard.setRecording(prefs.clipboardHistory)
        feedback(.control)
    }

    func selectClipboardEntry(_ entry: ClipboardEntry, optionHeld: Bool = NSEvent.modifierFlags.contains(.option)) {
        clipboard.copy(entry)
        feedback(.control)
        guard ClipboardRules.shouldPaste(pasteOnClick: prefs.clipboardPaste,
                                         trusted: AXIsProcessTrusted(),
                                         optionHeld: optionHeld) else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        NSApp.keyWindow?.resignKey()
        if !pinned { onCollapse?() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            ClipboardStore.synthesizePaste()
        }
    }

    func quickPasteClipboardIndex(_ index: Int) {
        guard clipboard.entries.indices.contains(index) else { return }
        let entry = clipboard.entries[index]
        showGestureHint("Copied #\(index + 1)")
        selectClipboardEntry(entry, optionHeld: false)
    }

    func selectTab(_ index: Int) {
        tabHoverWork?.cancel()
        if tab != index { NSApp.keyWindow?.makeFirstResponder(nil) }
        if tab != index { feedback(.control) }
        if tab != index { tabBeforeShortcut = tab }
        hoveredMixerApp = nil
        showingAwakeMenu = false
        showingOutputMenu = false
        showingTelemetryMenu = false
        if prefs.motionDuration > 0 {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                showingSections = false
                tab = index
            }
        } else {
            showingSections = false
            tab = index
        }
        if index == 1 { requestMediaRefresh() }
    }
    /// A section shortcut behaves like a toggle: pressing the mixer circle while
    /// the mixer is already on screen puts you back where you were, rather than
    /// leaving a button that looks pressed and does nothing.
    func toggleSection(_ index: Int) {
        if tab == index { selectTab(tabBeforeShortcut ?? defaultTab) } else { selectTab(index) }
    }
    func openTab(_ index: Int) { selectTab(index); onExpand?() }
    func runShortcut() {
        let name = prefs.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { settingsSection = "Layout"; onSettings?(); return }
        var components = URLComponents()
        components.scheme = "shortcuts"; components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        if let url = components.url, NSWorkspace.shared.open(url) { feedback(.control) }
        else { showGestureHint("Couldn’t open Shortcuts") }
    }
    /// One action for every state the Calendar card can be in.
    func requestCalendarAccess() {
        switch calendarAccess {
        case .notDetermined: calendar.request()
        case .denied: openPrivacyPane(PrivacyPane.calendars)
        case .granted: openCalendar()
        }
    }
    func openCalendar() { CalendarStore.openCalendar() }
    func openCalendarEvent(_ event: CalendarEventSnapshot) { CalendarStore.openEvent(event) }
    func requestReminderAccess() {
        switch reminderAccess {
        case .notDetermined: reminderStore.request()
        case .denied: openPrivacyPane(PrivacyPane.reminders)
        case .granted: reminderStore.refresh(force: true)
        }
    }
    /// Returns false when EventKit could not save the tick, so the tab only offers Undo
    /// for a completion that really happened.
    @discardableResult
    func completeReminder(_ reminder: ReminderSnapshot) -> Bool {
        let done = reminderStore.complete(reminder)
        if done { feedback(.control) }
        return done
    }
    @discardableResult
    func undoCompleteReminder(_ id: String) -> Bool {
        let undone = reminderStore.uncomplete(id)
        if undone { feedback(.control) }
        return undone
    }
    @discardableResult
    func addCalendarEvent(_ text: String) -> Bool {
        guard let draft = CalendarPlanner.draft(from: text, now: Date()) else { return false }
        let added = calendar.addEvent(draft)
        if added { feedback(.control) }
        return added
    }
    @discardableResult
    func addReminder(_ title: String, due: DateComponents? = nil,
                     repeats: ReminderPlanner.Repeat? = nil) -> Bool {
        let added = reminderStore.add(title, due: due, repeats: repeats)
        if added { feedback(.control) }
        return added
    }
    /// Pushes a task to one of the fixed later dates, or clears its date. `nil` is "Clear date".
    @discardableResult
    func rescheduleReminder(_ reminder: ReminderSnapshot, to snooze: ReminderPlanner.Snooze?) -> Bool {
        let due = snooze.map { $0.due(now: Date()) }
        let moved = reminderStore.reschedule(reminder.id, to: due)
        if moved { feedback(.control) }
        return moved
    }
    func clearCompletedDownloads() {
        transfers.clearCompleted()
        feedback(.control)
    }
    func removeCompletedDownload(_ id: String) {
        transfers.removeCompleted(id)
    }
    func airDropFiles(_ urls: [URL]) {
        let available = ShelfRules.available(urls) { FileManager.default.fileExists(atPath: $0.path) }.available
        guard !available.isEmpty else { return }
        feedback(.control)
        if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: available) {
            service.perform(withItems: available)
        } else {
            addFiles(available)
            shelfSelection = Set(available)
            notice = "AirDrop sheet ready in Shelf"
        }
    }
    func openReminders() { ReminderStore.openReminders() }
    func openMeeting(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return }
        NSWorkspace.shared.open(url)
    }
    func openPrivacyPane(_ anchor: String) {
        if let url = PrivacyPane.url(anchor) { NSWorkspace.shared.open(url) }
    }
    func hoverTab(_ index: Int, inside: Bool) {
        if inside { hoveredTab = index }
        else if hoveredTab == index { hoveredTab = nil }
        tabHoverWork?.cancel()
        guard inside, prefs.hoverTabs, tab != index else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentation == .full, self.contentVisible, self.hoveredTab == index,
                  self.prefs.hoverTabs, !self.interacting, !self.dropTarget, NSEvent.pressedMouseButtons == 0 else { return }
            self.selectTab(index)
        }
        tabHoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverDwell, execute: work)
    }
    func cancelExpandHover() {
        expandHoverWork?.cancel(); expandHoverWork = nil
        hoveredExpand = false
    }
    func hoverExpand(inside: Bool) {
        cancelExpandHover()
        hoveredExpand = inside
        guard inside, prefs.hoverTabs, presentation == .preview else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hoveredExpand, self.presentation == .preview, self.contentVisible,
                  self.prefs.hoverTabs, !self.interacting, !self.dropTarget, NSEvent.pressedMouseButtons == 0 else { return }
            self.onExpand?()
        }
        expandHoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverDwell, execute: work)
    }
    enum Feedback { case expansion, control, volume }
    func feedback(_ kind: Feedback) {
        guard prefs.hapticsEnabled, Date().timeIntervalSince(lastHaptic) > 0.075 else { return }
        switch kind {
        case .expansion: guard prefs.hapticExpansion else { return }
        case .control: guard prefs.hapticControls else { return }
        case .volume: guard prefs.hapticVolume else { return }
        }
        lastHaptic = Date()
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch prefs.hapticStyle {
        case "Crisp": pattern = .levelChange
        case "Firm": pattern = .generic
        default: pattern = .alignment
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
    func showGestureHint(_ text: String) {
        gestureHintWork?.cancel(); gestureHint = text
        let work = DispatchWorkItem { [weak self] in self?.gestureHint = "" }
        gestureHintWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }
    func setShelfNotice(_ text: String, duration: TimeInterval = 2.6) {
        noticeWork?.cancel()
        notice = text
        guard !text.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            if self?.notice == text { self?.notice = "" }
        }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
    private static var shelfStorageFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let folder = base.appendingPathComponent("Island/ShelfFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    private func materializeIfEphemeral(_ rawURL: URL) -> URL {
        let canonical = ShelfRules.canonicalFileURL(rawURL)
        guard ShelfRules.isEphemeralPath(canonical.path),
              FileManager.default.fileExists(atPath: canonical.path) else {
            return canonical
        }
        let folder = Self.shelfStorageFolder
        let name = canonical.lastPathComponent.isEmpty ? "Item" : canonical.lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var dest = folder.appendingPathComponent(name)
        var counter = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            let numbered = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            dest = folder.appendingPathComponent(numbered)
            counter += 1
        }
        if (try? FileManager.default.copyItem(at: canonical, to: dest)) != nil {
            return dest.standardizedFileURL
        }
        return canonical
    }
    @discardableResult
    func resolveShelfFile(_ url: URL) -> URL? {
        let canonical = ShelfRules.canonicalFileURL(url)
        if FileManager.default.fileExists(atPath: canonical.path) {
            if canonical != url { replaceShelfURL(old: url, new: canonical) }
            if let bm = try? canonical.bookmarkData(options: [.minimalBookmark]) {
                shelfBookmarks[canonical.path] = bm
            }
            return canonical
        }
        // 1. Try resolving saved bookmark if the file was moved or renamed in Finder
        if let bmData = shelfBookmarks[url.path] ?? shelfBookmarks[canonical.path] {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: bmData,
                                       options: [.withoutUI, .withoutMounting],
                                       relativeTo: nil,
                                       bookmarkDataIsStale: &stale) {
                let resolvedCanonical = ShelfRules.canonicalFileURL(resolved)
                if !resolvedCanonical.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: resolvedCanonical.path) {
                    replaceShelfURL(old: url, new: resolvedCanonical)
                    return resolvedCanonical
                }
            }
        }
        // 2. Fallback for screenshots dragged from the macOS floating HUD before macOS moved them to ~/Screenshots or ~/Desktop
        let fileName = canonical.lastPathComponent
        if !fileName.isEmpty {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let candidateDirs = [
                ScreenshotRules.folder(),
                Self.shelfStorageFolder,
                home.appendingPathComponent("Desktop", isDirectory: true),
                home.appendingPathComponent("Downloads", isDirectory: true)
            ]
            for dir in candidateDirs {
                let candidate = dir.appendingPathComponent(fileName).standardizedFileURL
                if FileManager.default.fileExists(atPath: candidate.path) {
                    replaceShelfURL(old: url, new: candidate)
                    return candidate
                }
            }
        }
        return nil
    }
    private func replaceShelfURL(old: URL, new: URL) {
        if let idx = files.firstIndex(of: old) {
            if files.contains(new) && files[idx] != new {
                files.remove(at: idx)
            } else {
                files[idx] = new
            }
        }
        if shelfSelection.contains(old) {
            shelfSelection.remove(old)
            shelfSelection.insert(new)
        }
        if shelfAnchor == old { shelfAnchor = new }
        if let icon = fileIcons.removeValue(forKey: old) { fileIcons[new] = icon }
        shelfBookmarks.removeValue(forKey: old.path)
        if let bm = try? new.bookmarkData(options: [.minimalBookmark]) {
            shelfBookmarks[new.path] = bm
        }
        saveShelf()
    }
    func saveShelf() {
        prefs.store.set(prefs.rememberFiles ? ShelfRules.paths(for: files) : [], forKey: "shelf")
        if prefs.rememberFiles {
            // Everything written from here is newest-first, which is what tells a later launch not
            // to turn the saved order over again.
            prefs.store.set(true, forKey: "shelfNewestFirstV1")
            let validPaths = Set(files.map(\.path))
            shelfBookmarks = shelfBookmarks.filter { validPaths.contains($0.key) }
            prefs.store.set(shelfBookmarks, forKey: "shelfBookmarks")
        } else {
            prefs.store.removeObject(forKey: "shelfBookmarks")
        }
    }
    func addFiles(_ urls: [URL]) {
        let prepared = urls.map { materializeIfEphemeral($0) }
        for url in prepared {
            if let bm = try? url.bookmarkData(options: [.minimalBookmark]) {
                shelfBookmarks[url.path] = bm
            }
        }
        // Newest first: a photo snapped in Mirror, a download that just landed, or a screenshot
        // added from Shots is at the top of the shelf, where it can be picked up without scrolling.
        let added = ShelfRules.adding(prepared, to: files)
        if added != files { files = added }
        setShelfNotice("")
        saveShelf()
    }
    func removeFile(_ url: URL) {
        shelfSelection.remove(url)
        if shelfAnchor == url { shelfAnchor = nil }
        files.removeAll { $0 == url }
        fileIcons.removeValue(forKey: url)
        shelfBookmarks.removeValue(forKey: url.path)
        saveShelf()
    }
    func clearFiles() {
        shelfSelection = []
        shelfAnchor = nil
        files.removeAll()
        fileIcons.removeAll()
        shelfBookmarks.removeAll()
        saveShelf()
    }
    func icon(_ url: URL) -> NSImage {
        if let icon = fileIcons[url] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path); fileIcons[url] = icon; return icon
    }
    func openFile(_ url: URL) {
        guard let resolved = resolveShelfFile(url) else {
            setShelfNotice("File no longer on disk")
            return
        }
        if !NSWorkspace.shared.open(resolved) {
            NSWorkspace.shared.activateFileViewerSelecting([resolved])
        }
    }
    func chooseFiles() {
        interacting = true
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true; panel.canChooseDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            self.interacting = false
            if response == .OK { self.addFiles(panel.urls); self.tab = 2; self.onExpand?() }
        }
    }
    func startAwake(_ minutes: Int) {
        if awakeUntil != nil { awakeService.stop() }
        if awakeService.start() {
            awakeTargetMinutes = minutes
            if minutes <= 0 {
                awakeIndefinite = true
                awakeUntil = .distantFuture
                awakeMinutes = 0
            } else {
                awakeIndefinite = false
                awakeUntil = Date().addingTimeInterval(Double(minutes * 60))
                awakeMinutes = minutes
            }
        } else {
            notice = "Couldn’t enable Keep Awake."
        }
    }
    func stopAwake() { awakeService.stop(); awakeUntil = nil; awakeMinutes = 0; awakeIndefinite = false; awakeTargetMinutes = nil }
    func toggleWeatherUnit() {
        let current = WeatherUnit(rawValue: prefs.weatherUnit) ?? .celsius
        prefs.weatherUnit = current.toggled.rawValue
        feedback(.control)
    }
    var weatherStatusText: String {
        switch weatherStatus {
        case .idle: return "Weather has not loaded yet."
        case .loading: return "Updating…"
        case .ready(let date):
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "HH:mm"
            return "Updated \(formatter.string(from: date))"
        case .failed(let message): return message
        }
    }
    func refreshWeather(force: Bool = false) {
        guard force || !weatherStatus.isLoading else { return }
        weatherRevision += 1
        let revision = weatherRevision
        let targetCity = prefs.weatherCity
        weatherStatus = .loading
        weatherError = ""
        weatherClient.fetch(targetCity) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.weatherRevision == revision else { return }
                switch result {
                case .success(let snapshot):
                    self.weather = snapshot
                    self.weatherStatus = .ready(snapshot.fetchedAt)
                    self.weatherError = ""
                    if let data = try? JSONEncoder().encode(snapshot) {
                        self.prefs.store.set(data, forKey: "weatherCache")
                    }
                case .failure(let error):
                    self.weatherStatus = .failed(error.localizedDescription)
                    self.weatherError = error.localizedDescription
                }
            }
        }
    }
    func searchWeather() {
        let query = weatherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { weatherError = "Type a city first."; return }
        guard !weatherSearching else { return }
        weatherSearching = true
        weatherError = ""
        weatherClient.search(query) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.weatherSearching = false
                switch result {
                case .success(let cities):
                    self.weatherResults = cities
                    if cities.isEmpty { self.weatherError = "No places found. Try a broader name." }
                case .failure(let error):
                    self.weatherResults = []
                    self.weatherError = error.localizedDescription
                }
            }
        }
    }
    func selectWeatherCity(_ city: WeatherCity) {
        prefs.weatherCity = city
        if !prefs.savedWeatherCities.contains(where: { $0.id == city.id }) {
            prefs.savedWeatherCities = WeatherPlanner.insertingCity(city, into: prefs.savedWeatherCities)
        }
        weatherQuery = city.name
        weatherResults = []
        weatherError = ""
        feedback(.control)
        refreshWeather(force: true)
    }
    func removeSavedWeatherCity(_ city: WeatherCity) {
        prefs.savedWeatherCities = WeatherPlanner.removingCity(city, from: prefs.savedWeatherCities, keeping: prefs.weatherCity)
    }
    func shutdown() {
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes); CFRunLoopSourceInvalidate(powerSource) }
        powerSource = nil
        cancelExpandHover()
        audioOutputs.stop()
        bluetooth.stop()
        calendar.stop()
        reminderStore.stop()
        spectrum.stop()
        cameraMirror.stop()
        screenWatcher.stopWatching()
        focusAudio.stop()
        persistTimer(); saveShelf(); stopAwake(); tabHoverWork?.cancel(); gestureHintWork?.cancel()
        // The clipboard writes on its own queue; quitting must not leave the last copy in flight.
        clipboard.flushPendingWrites()
        for token in mediaObservers { DistributedNotificationCenter.default().removeObserver(token) }
        mediaObservers.removeAll()
    }

    /// Ask each running native player (Apple Music/Spotify) whether it is actively playing,
    /// without touching `currentItem`. Safe on a running-but-idle app.
    static func nativePlayingProbe(players: [String]) -> String {
        var script = "set output to \"stopped\"\n"
        for name in players {
            script += """
            if output is not "playing" then
            try
            tell application "\(name)"
            if player state is playing then set output to "playing"
            end tell
            end try
            end if
            """
            script += "\n"
        }
        script += "return output"
        return script
    }
}

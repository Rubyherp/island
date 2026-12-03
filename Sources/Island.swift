import AppKit
import os
import SwiftUI
import QuartzCore
import Combine
import Carbon.HIToolbox

final class GlobalHotKey {
    var onTrigger: (() -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var currentSpec: GlobalShortcutSpec = .off

    func sync(_ spec: GlobalShortcutSpec) {
        guard spec != currentSpec else { return }
        stop()
        currentSpec = spec
        guard let (keyCode, modifiers) = spec.binding else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let box = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { box.onTrigger?() }
            return noErr
        }, 1, &eventType, selfPtr, &handlerRef)
        let hotKeyID = EventHotKeyID(signature: OSType(0x49534C44), id: 1)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func stop() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef); self.hotKeyRef = nil }
        if let handlerRef { RemoveEventHandler(handlerRef); self.handlerRef = nil }
        currentSpec = .off
    }
}

#if !ISLAND_LAYOUT_TESTS
@main
struct IslandMain {
    static func main() {
        // `Island --version` prints the identity the menu shows, so an installed build can be
        // checked from a shell instead of by eye.
        if CommandLine.arguments.contains("--version") {
            print(AppInfo.identity)
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

#endif

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let log = Logger(subsystem: "local.island.desktop", category: "hud")
    let prefs = Preferences()
    lazy var model = IslandState(prefs: prefs)
    var panel: IslandPanel!
    /// The display hosting the live panel. Starts at the preference and moves when you use another
    /// display's island, so "the display I picked" is a starting point rather than a cage.
    var activeScreenID: String?
    var mirrors: [String: MirrorSurface] = [:]
    let activityPresenter = ActivityPresenter()
    let hudPresenter = HudPresenter()
    let keyTap = MediaKeyTap()
    var clock: Timer?
    var schedule = TickSchedule()
    var displayAsleep = false
    var sleepObservers: [NSObjectProtocol] = []
    let shelfPreview = ShelfPreviewController()
    var settingsWindow: NSWindow?
    var onboardingWindow: NSWindow?
    var statusItem: NSStatusItem!
    var pointerWork: DispatchWorkItem?
    var pointerMonitor: Any?
    var dragMonitor: Any?
    var dragPasteboardChange = -1
    var dragCarriesFiles = false
    let globalHotKey = GlobalHotKey()
    var monitor: Any?
    var intent = HoverIntent()
    var musicGesture = MusicGesture()
    var animationUntil = Date.distantPast
    var showUntil = Date.distantPast
    var transition = 0
    var subscriptions = Set<AnyCancellable>()
    let bodyHeight: CGFloat = 240
    var screen: NSScreen? {
        if let active = activeScreenID, let hosted = NSScreen.screens.first(where: { Self.id($0) == active }) { return hosted }
        if let selected = NSScreen.screens.first(where: { Self.id($0) == prefs.screenID }) { return selected }
        return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first
    }
    static func id(_ screen: NSScreen) -> String { (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "auto" }
    static func number(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    static func isBuiltIn(_ screen: NSScreen) -> Bool { CGDisplayIsBuiltin(number(screen)) != 0 }
    static func info(_ screen: NSScreen) -> ScreenInfo {
        ScreenInfo(id: id(screen), frame: screen.frame, safeTop: screen.safeAreaInsets.top,
                   name: screen.localizedName, builtIn: isBuiltIn(screen))
    }
    var builtInScreenID: String? { NSScreen.screens.first(where: Self.isBuiltIn).map(Self.id) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Reopening a second copy should reveal the running app, not create overlapping islands.
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: "local.island.desktop").first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            other.activate(options: []); NSApp.terminate(nil); return
        }
        if let iconURL = Bundle.main.url(forResource: "Island", withExtension: "icns") {
            NSApp.applicationIconImage = NSImage(contentsOf: iconURL)
        }
        model.tab = prefs.visibleTabs.first ?? 0
        panel = makeIslandPanel(model: model, prefs: prefs)
        panel.onPointerEvent = { [weak self] in self?.trackPointer() }
        panel.hitTestScreenRect = { [weak self] in
            guard let self else { return .zero }
            return self.visibleFrame(presentation: self.model.presentation).insetBy(dx: -6, dy: -6)
        }
        panel.pillScreenRect = { [weak self] in
            guard let self else { return .zero }
            return self.pillFrame(presentation: self.model.presentation)
        }
        panel.isFullContentVisible = { [weak self] in
            guard let self else { return false }
            return self.model.contentVisible && self.model.presentation == .full
                && !self.model.dropTarget && !self.model.airDropTarget
        }
        globalHotKey.onTrigger = { [weak self] in self?.toggleViaShortcut() }
        syncGlobalHotKey()
        model.onActivity = { [weak self] card in
            guard let self else { return }
            self.activityPresenter.show(card, below: self.visibleFrame(presentation: self.model.presentation), color: self.prefs.color)
        }
        activityPresenter.onAction = { [weak self] card in
            guard let self else { return }
            switch card.kind {
            case .timer:
                if card.actionLabel == "Break" && !self.model.session.running {
                    self.model.startBreak(5)
                }
                self.model.openTab(IslandTab.focus.rawValue)
            case .output:
                self.model.openTab(IslandTab.mixer.rawValue)
            case .power, .system:
                self.model.openTab(IslandTab.system.rawValue)
            case .calendar:
                if let url = card.url { self.model.openMeeting(url) }
                else if let url = card.calendarURL { NSWorkspace.shared.open(url) }
                else { self.model.openTab(IslandTab.calendar.rawValue) }
            case .download:
                if self.prefs.downloadsAutoShelf {
                    self.model.openTab(IslandTab.shelf.rawValue)
                } else {
                    self.model.openTab(IslandTab.downloads.rawValue)
                }
            }
        }
        model.onShelfFocus = { [weak self] in self?.panel.makeKey(); self?.panel.makeFirstResponder(self?.panel.contentView) }
        model.onTextInputFocus = { [weak self] in self?.panel.makeKey() }
        model.onShelfPreview = { [weak self] urls in self?.shelfPreview.show(urls) }
        model.onPreviewImage = { [weak self] url in self?.shelfPreview.show([url], title: "Clipboard Image") }
        // A click on the notch or the preview puts the pointer at the panel, so it
        // must not be held for a fixed two seconds: the closing delay decides.
        model.onExpand = { [weak self] in self?.presentPanel(grace: false) }
        model.onPreview = { [weak self] in self?.showPreview() }
        model.onAutoPeek = { [weak self] duration in
            guard let self, self.model.presentation == .compact else { return }
            self.showUntil = Date().addingTimeInterval(max(1.5, duration))
            self.setPresentation(.preview)
            self.panel.orderFrontRegardless()
            self.trackPointer()
        }
        model.onCollapse = { [weak self] in self?.collapse() }
        model.onSettings = { [weak self] in self?.settings() }
        model.onHUD = { [weak self] kind in
            guard let self else { return }
            self.hudPresenter.show(kind, below: self.hudAnchor(for: kind), color: self.prefs.color,
                                   motion: self.prefs.motionDuration == 0 ? 0 : 0.18)
            Diagnostics.shared.hud = HUDDiagnosis(label: kind.accessibilityLabel, at: Date(),
                                                  screen: self.screen?.localizedName ?? "no display")
        }
        keyTap.handle = { [weak self] action in self?.handleSystemKey(action) ?? false }
        prefs.onChange = { [weak self] in
            guard let self else { return }
            if !self.model.expanded && !self.prefs.visibleTabs.contains(self.model.tab) {
                self.model.selectTab(self.model.defaultTab)
            }
            self.configureScreen()
            self.model.refreshCalendar()
            self.syncAudio()
            self.model.saveShelf()
            self.model.mediaError = false
            if !self.prefs.activityCards { self.activityPresenter.dismiss() }
            self.syncSystemHUD()
            self.syncGlobalHotKey()
            self.statusItem?.isVisible = self.prefs.showMenuBarIcon
            LoginItem.sync(enabled: self.prefs.launchAtLogin)
        }
        let playingPublisher: AnyPublisher<Bool, Never> = model.$playing.eraseToAnyPublisher()
        let activityPublisher: AnyPublisher<Bool, Never> = model.$session.map { $0.hasActivity }.eraseToAnyPublisher()
        let awakePublisher: AnyPublisher<Bool, Never> = model.$awakeUntil.map { $0 != nil }.eraseToAnyPublisher()
        let calendarPublisher: AnyPublisher<Bool, Never> = model.$calendarBadge.map { !$0.isEmpty }.eraseToAnyPublisher()
        let activityState: AnyPublisher<(Bool, Bool, Bool, Bool), Never> = playingPublisher
            .combineLatest(activityPublisher, awakePublisher, calendarPublisher)
            .removeDuplicates { lhs, rhs in
                lhs.0 == rhs.0 && lhs.1 == rhs.1 && lhs.2 == rhs.2 && lhs.3 == rhs.3
            }
            .eraseToAnyPublisher()
        activityState
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                self?.configureScreen(animated: true)
                self?.syncAudio()
            }.store(in: &subscriptions)
        // These three can create or remove a compact wing without changing the
        // playback/focus/calendar state above. The initial value is covered by
        // the configureScreen() call below; react only to later transitions.
        model.$weather.map { $0 != nil }.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.configureScreen(animated: true) }
            .store(in: &subscriptions)
        model.mixer.$hasLevels.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.configureScreen(animated: true) }
            .store(in: &subscriptions)
        model.$downloads.map { !$0.isEmpty }.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.configureScreen(animated: true) }
            .store(in: &subscriptions)
        let playerPublisher: AnyPublisher<String, Never> = model.$player.removeDuplicates().eraseToAnyPublisher()
        playerPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncAudio() }.store(in: &subscriptions)
        DispatchQueue.main.async { [weak self] in self?.model.requestMediaRefresh() }
        configureScreen()
        panel.orderFrontRegardless()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "capsule.inset.filled", accessibilityDescription: "Island")
        let menu = NSMenu()
        // The build you are actually running, before any of the things you can do with it.
        let identity = menu.addItem(withTitle: "Island \(AppInfo.identity)", action: nil, keyEquivalent: "")
        identity.isEnabled = false
        menu.addItem(.separator())
        let entries: [(String, Selector, String)] = [
            ("Show Island", #selector(show), ""), ("Show Preview", #selector(showPreview), ""), ("Pin / unpin Island", #selector(pin), ""),
            ("Settings…", #selector(settings), ","), ("Welcome to Island", #selector(showWelcome), ""),
            ("What’s New", #selector(showWhatsNew), ""), ("Check for Updates…", #selector(checkForUpdates), ""),
            ("Quit Island", #selector(quit), "q")]
        for (title, action, key) in entries { let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self }
        statusItem.menu = menu
        statusItem.isVisible = prefs.showMenuBarIcon
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.presentOnboardingIfNeeded() }
        // One check at launch (checkForUpdates decides whether one is due), so the answer is
        // ready before anyone opens the About pane.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.model.checkForUpdates() }
        let appMenu = NSMenu(); let submenu = NSMenu(); let top = NSMenuItem(); top.submenu = submenu; appMenu.addItem(top)
        for (title, action, key) in [("Show Island", #selector(show), "i"), ("Show Preview", #selector(showPreview), "p"), ("Pin / unpin Island", #selector(pin), "P")] {
            let item = submenu.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self
        }
        let settingsItem = submenu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ","); settingsItem.target = self
        let quitItem = submenu.addItem(withTitle: "Quit Island", action: #selector(quit), keyEquivalent: "q"); quitItem.target = self
        let edit = NSMenu(title: "Edit")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit; appMenu.addItem(editItem)
        for (title, selector, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        NSApp.mainMenu = appMenu
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Waking, unlocking and switching spaces all change what the session tap and the overlay
        // are attached to. Re-arm the tap and put the overlay back in front afterwards.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.syncSystemHUD()
                self.hudPresenter.reassert()
            }
        }
        // One clock drives every periodic job: the session tick, the media-key watchdog, the
        // clipboard, Bluetooth and weather. See `TickSchedule`, which owns the cadences.
        startClock()
        syncSystemHUD()
        // Repair the agent at launch, so a copy that moved after it was enabled still opens at login.
        LoginItem.sync(enabled: prefs.launchAtLogin)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            if event.type == .scrollWheel { return self?.handleScroll(event) == true ? nil : event }
            if let self, let previewWindow = self.shelfPreview.window, event.window === previewWindow {
                if [49, 53].contains(event.keyCode) { self.shelfPreview.close(); return nil }
                if event.keyCode == 123 && self.shelfPreview.index > 0 { self.shelfPreview.index -= 1; return nil }
                if event.keyCode == 124 && self.shelfPreview.index + 1 < self.shelfPreview.urls.count { self.shelfPreview.index += 1; return nil }
            }
            if let self, event.window === self.panel, self.model.presentation == .full {
                let editing = self.panel.firstResponder is NSTextView
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                let command = flags == .command
                let option = flags == .option
                if let nav = KeyboardNavigation.action(characters: event.charactersIgnoringModifiers,
                                                       command: command,
                                                       option: option,
                                                       editingText: editing,
                                                       currentTab: self.model.tab,
                                                       displayTabs: self.model.displayTabs) {
                    switch nav {
                    case .selectTab(let target), .cycleTab(let target):
                        self.model.selectTab(target)
                    case .toggleSectionsGallery:
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            self.model.showingSections.toggle()
                        }
                    case .focusSearch:
                        self.model.focusActiveTabInput()
                    case .quickPasteClipboard(let index):
                        self.model.quickPasteClipboardIndex(index)
                    }
                    return nil
                }
                if self.model.tab == 2, !editing {
                    if event.keyCode == 49 { self.model.previewSelection(); return nil }
                    if event.keyCode == 0, event.modifierFlags.contains(.command) { self.model.shelfSelection = Set(self.model.files); return nil }
                    if event.keyCode == 8, event.modifierFlags.contains(.command) { self.model.copySelectionToPasteboard(); return nil }
                }
            }
            if event.keyCode == 53, event.window === self?.panel {
                if self?.model.showingTelemetryMenu == true { self?.model.showingTelemetryMenu = false; return nil }
                if self?.model.showingAwakeMenu == true { self?.model.showingAwakeMenu = false; return nil }
                if self?.model.showingOutputMenu == true { self?.model.showingOutputMenu = false; return nil }
                if self?.model.showingSections == true { self?.model.showingSections = false; return nil }
                self?.collapse(); return nil
            }
            return event
        }
        model.$dropTarget.removeDuplicates().sink { [weak self] targeted in
            if targeted { self?.model.tab = 2; self?.show() }
            else { self?.trackPointer() }
        }.store(in: &subscriptions)
        model.$airDropTarget.removeDuplicates().sink { [weak self] targeted in
            if targeted { self?.model.tab = 2; self?.show() }
            else { self?.trackPointer() }
        }.store(in: &subscriptions)
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.handleGlobalDrag(event)
        }
        model.$interacting.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.trackPointer() }
            .store(in: &subscriptions)
        model.$pinned.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.trackPointer() }
            .store(in: &subscriptions)
    }
    /// One pill per display that is not hosting the panel. They are deliberately inert beyond
    /// "open here": the panel itself never exists twice, so there is never a second island whose
    /// expanded state has to be kept in step with this one.
    func syncMirrors() {
        let screens = NSScreen.screens.map(Self.info)
        let active = screen.map(Self.id) ?? ""
        let wanted = prefs.islandsOnEveryDisplay ? IslandSurfaces.mirrors(active: active, screens: screens) : []
        for (id, mirror) in mirrors where !wanted.contains(id) {
            mirror.panel.orderOut(nil)
            mirrors.removeValue(forKey: id)
        }
        for id in wanted {
            guard let host = NSScreen.screens.first(where: { Self.id($0) == id }) else { continue }
            let placement = IslandSurfaces.placement(Self.info(host), restingWidth: Self.restingWidth(for: host))
            if let existing = mirrors[id], existing.placement == placement {
                existing.panel.orderFrontRegardless()
                continue
            }
            mirrors[id]?.panel.orderOut(nil)
            mirrors[id] = makeMirror(placement: placement, screenID: id)
        }
    }

    func makeMirror(placement: IslandPlacement, screenID: String) -> MirrorSurface {
        let pill = placement.pill
        // Reserve the largest possible pair of wings. Activity can begin after this panel is made,
        // and the mirror must not clip or shrink into the old no-notch capsule when that happens.
        let maximum = IslandSurfaces.compactPill(placement, showsActivity: true, wingWidth: 52)
        let stage = maximum.insetBy(dx: -16, dy: -16)
        let panel = IslandPanel(contentRect: stage, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.hitTestScreenRect = { [weak self] in
            guard let self else { return pill }
            return IslandSurfaces.compactPill(placement,
                                              showsActivity: self.model.showsCompactActivity,
                                              wingWidth: self.model.wingWidth).insetBy(dx: -10, dy: -10)
        }
        panel.pillScreenRect = { [weak self] in
            guard let self else { return pill }
            return IslandSurfaces.compactPill(placement,
                                              showsActivity: self.model.showsCompactActivity,
                                              wingWidth: self.model.wingWidth)
        }
        panel.isFullContentVisible = { false }
        let host = MirrorHostingView(rootView: MirrorIslandView(
            model: model, prefs: prefs, placement: placement,
            onPreview: { [weak self] in self?.adopt(screenID: screenID, full: false) },
            onOpen: { [weak self] in self?.adopt(screenID: screenID) }))
        host.sizingOptions = []
        host.wantsLayer = true
        host.frame = NSRect(origin: .zero, size: stage.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.setFrame(stage, display: true)
        panel.orderFrontRegardless()
        return MirrorSurface(panel: panel, placement: placement)
    }

    /// Hand the panel to another display. The island you touched becomes the real one; every other
    /// display keeps a pill, including the one it left.
    func adopt(screenID: String, full: Bool = true) {
        if screenID != (screen.map(Self.id) ?? "") {
            activeScreenID = screenID
            configureScreen(animated: false)
            // A handoff can arrive while the old display's opening animation is still settling.
            // Geometry must follow the island that was hovered even when presentation state cannot
            // be reset yet, otherwise the shared panel opens on the display it just left.
            if panel.frame != stageFrame { setPanelFrameImmediate(stageFrame) }
            syncMirrors()
        }
        showUntil = Date().addingTimeInterval(PanelHold.afterShow(grace: false, motion: prefs.motionDuration))
        setPresentation(full ? .full : .preview)
        panel.orderFrontRegardless()
        if full { panel.makeKey() }
        trackPointer()
    }

    func configureScreen(animated: Bool = false) {
        guard let screen, panel != nil else { return }
        let inset = max(30, screen.safeAreaInsets.top)
        model.topInset = inset
        model.hasNotch = screen.safeAreaInsets.top > 0
        model.nativeNotchWidth = Self.restingWidth(for: screen)
        // A no-notch display treats the 192pt fallback as a virtual notch, so the same two activity
        // wings and the same opening silhouette are used on every display.
        let nextCompactWidth = model.nativeNotchWidth + (model.showsCompactActivity ? model.wingWidth * 2 : 0)
        if !prefs.hoverBounce && model.compactBounced { model.compactBounced = false }
        if animated, prefs.motionDuration > 0, !model.transitioning, model.presentation == .compact, nextCompactWidth != model.compactWidth {
            if panel.frame != stageFrame { setPanelFrameImmediate(stageFrame) }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                model.compactWidth = nextCompactWidth
            }
            activityPresenter.position(below: visibleFrame(presentation: model.presentation))
            return
        }
        model.compactWidth = nextCompactWidth
        // Screen routing is independent of the SwiftUI presentation transition. In particular,
        // hovering another display during an opening/closing animation must move the NSPanel now.
        if panel.frame != stageFrame { setPanelFrameImmediate(stageFrame) }
        activityPresenter.position(below: visibleFrame(presentation: model.presentation))
        guard !model.transitioning else {
            syncMirrors()
            return
        }
        transition += 1
        animationUntil = .distantPast
        model.contentVisible = model.expanded
        syncMirrors()
    }
    /// Resizes the transparent NSPanel and flushes NSHostingView layout with CoreAnimation
    /// actions disabled so a subsequent SwiftUI `withAnimation` never animates the window bounds.
    func setPanelFrameImmediate(_ rect: NSRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(rect, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        CATransaction.commit()
    }
    func syncAudio() {
        model.syncAudio()
    }
    static func restingWidth(for screen: NSScreen) -> CGFloat {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            return right.minX - left.maxX
        }
        return 192
    }
    /// The visible compact pill rect on screen (excluding the transparent bounce-overshoot margin).
    func compactPillFrame(bounced: Bool) -> NSRect {
        guard let screen else { return .zero }
        let size = CompactBounce.size(restingWidth: model.compactWidth, topInset: model.topInset, bounced: bounced)
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
    }
    /// The exact screen rect of the black island pill (excluding outer corner-button gutters).
    func pillFrame(presentation: IslandPresentation) -> NSRect {
        guard let screen else { return .zero }
        switch presentation {
        case .compact:
            return compactPillFrame(bounced: model.compactBounced)
        case .preview:
            let w = prefs.previewWidth
            let h = model.topInset + 116
            return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
        case .full:
            let w = prefs.fullWidth
            let h = model.topInset + bodyHeight
            return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
        }
    }
    /// The visible island rect for hit-testing and positioning HUD/activity cards below the panel.
    func visibleFrame(presentation: IslandPresentation) -> NSRect {
        guard let screen else { return .zero }
        switch presentation {
        case .compact:
            return compactPillFrame(bounced: model.compactBounced)
        case .preview:
            let w = prefs.previewWidth
            let h = model.topInset + 116
            return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
        case .full:
            let w = prefs.fullWidth + (prefs.cornerControls ? CornerLayout.gutter * 2 : 0)
            let h = model.topInset + bodyHeight
            return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
        }
    }
    /// Constant transparent canvas across all presentations so `panel.setFrame` is only called
    /// on screen/settings changes and never mid-animation.
    var stageFrame: NSRect {
        guard let screen else { return .zero }
        let fullStage = prefs.fullWidth + (prefs.cornerControls ? CornerLayout.gutter * 2 : 0)
        let compactStage = CompactBounce.stageSize(restingWidth: model.compactWidth, topInset: model.topInset, hoverBounce: true).width
        let w = max(fullStage, max(prefs.previewWidth, compactStage)) + 32
        let h = model.topInset + bodyHeight + 18
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
    }
    func setPresentation(_ presentation: IslandPresentation) {
        guard model.presentation != presentation else { return }
        let opening = presentation.rawValue > model.presentation.rawValue
        transition += 1
        let revision = transition
        let duration = prefs.transitionDuration(expanding: opening)
        animationUntil = Date().addingTimeInterval(duration == 0 ? 0 : duration * 0.85)
        let previous = model.presentation
        model.hoveredTab = nil; model.tabHoverWork?.cancel()
        // The hover preview stays silent; only the full panel opening or closing taps back.
        if ExpansionFeedback.taps(previous: previous, next: presentation) { model.feedback(.expansion) }
        if presentation != .full { model.showingAwakeMenu = false; model.showingOutputMenu = false; model.showingTelemetryMenu = false; panel.makeFirstResponder(nil); panel.resignKey() }
        let targetVisible = visibleFrame(presentation: presentation)
        if duration == 0 {
            model.transitioning = false
            model.compactBounced = false
            model.contentVisible = presentation != .compact
            model.widthPresentation = presentation
            model.presentation = presentation
            if presentation == .compact { model.resetToDefaultTab() }
        } else {
            model.transitioning = true
            if opening {
                // Width leads along the top bar so the panel drops down from the notch
                // instead of ballooning out from the left and right sides.
                withAnimation(.spring(response: max(0.15, duration * 0.95), dampingFraction: 0.94)) {
                    model.compactBounced = false
                    model.widthPresentation = presentation
                }
                withAnimation(.spring(response: max(0.25, duration * 1.50), dampingFraction: 0.86)) {
                    model.presentation = presentation
                }
                if previous != .compact {
                    model.contentVisible = false
                }
                withAnimation(.easeOut(duration: 0.15).delay(max(0.09, duration * 0.6))) {
                    model.contentVisible = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.06)) {
                    model.contentVisible = false
                }
                if presentation != .compact {
                    withAnimation(.easeOut(duration: 0.14).delay(0.06)) {
                        model.contentVisible = true
                    }
                }
                withAnimation(.spring(response: max(0.20, duration * 1.20), dampingFraction: 0.92)) {
                    model.compactBounced = false
                    model.presentation = presentation
                }
                withAnimation(.spring(response: max(0.24, duration * 1.40), dampingFraction: 0.92)) {
                    model.widthPresentation = presentation
                }
            }
            let settleDelay = max(0.30, duration * 1.75)
            DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [weak self] in
                guard let self, self.transition == revision else { return }
                self.model.transitioning = false
                self.model.widthPresentation = presentation
                self.model.contentVisible = presentation != .compact
                if presentation == .compact { self.model.resetToDefaultTab() }
                self.trackPointer()
            }
        }
        activityPresenter.position(below: targetVisible, animated: duration > 0)
        hudPresenter.position(below: targetVisible, animated: duration > 0)
        if presentation != .compact { model.refreshVolume(); model.refreshBattery(); model.requestMediaRefresh() }
        syncPointerMonitor()
    }
    func trackPointer() {
        guard panel != nil else { return }
        let now = Date.timeIntervalSinceReferenceDate
        let openDelay = prefs.openDelay
        let closeDelay = prefs.closingDelay
        let point = NSEvent.mouseLocation
        let hitRect = model.expanded ? visibleFrame(presentation: model.presentation).insetBy(dx: -7, dy: -7) : compactPillFrame(bounced: model.compactBounced)
        let inside = hitRect.contains(point)
        let editing = panel.isKeyWindow && panel.firstResponder is NSTextView
        let held = model.pinned || model.interacting || model.dropTarget || model.airDropTarget || editing || NSEvent.pressedMouseButtons != 0 || Date() < showUntil
        let opensOnHover = CompactBounce.opensOnHover(hoverEnabled: prefs.hoverEnabled, hoverBounce: prefs.hoverBounce)
        let action = intent.action(inside: inside, expanded: model.expanded, held: held, hoverEnabled: opensOnHover, now: now, openDelay: openDelay, closeDelay: closeDelay)
        // Record entry/exit while a resize is still animating so dwell time is
        // measured from the real pointer event, not from the animation's end.
        if Date() < animationUntil {
            schedulePointerWakeup(now: now, openDelay: openDelay, closeDelay: closeDelay)
            syncPointerMonitor()
            return
        }
        if let action {
            setPresentation(action ? (prefs.hoverPreview ? .preview : .full) : .compact)
            schedulePointerWakeup(now: now, openDelay: openDelay, closeDelay: closeDelay)
            syncPointerMonitor()
            return
        }
        let bounced = CompactBounce.isBounced(inside: inside, presentation: model.presentation,
                                              dropTarget: model.dropTarget, hoverBounce: prefs.hoverBounce,
                                              suppressUntilExit: intent.suppressUntilExit)
        setCompactBounce(bounced)
        schedulePointerWakeup(now: now, openDelay: openDelay, closeDelay: closeDelay)
        syncPointerMonitor()
    }
    func schedulePointerWakeup(now: TimeInterval, openDelay: Double, closeDelay: Double) {
        pointerWork?.cancel(); pointerWork = nil
        let delay: TimeInterval?
        if Date() < animationUntil {
            delay = max(0.01, animationUntil.timeIntervalSinceNow + 0.005)
        } else if Date() < showUntil {
            delay = max(0.01, showUntil.timeIntervalSinceNow + 0.005)
        } else if let deadline = intent.deadline(openDelay: openDelay, closeDelay: closeDelay) {
            delay = max(0.01, deadline - now + 0.005)
        } else {
            delay = nil
        }
        guard let delay else { return }
        let work = DispatchWorkItem { [weak self] in self?.trackPointer() }
        pointerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    /// A global mouse-move monitor is only attached while expanded, bounced,
    /// timing a hover intent, or while the pointer sits inside the panel stage —
    /// zero wakeups while resting in compact mode away from the notch.
    func syncPointerMonitor() {
        let insideStage = panel != nil && visibleFrame(presentation: model.presentation).insetBy(dx: -32, dy: -18).contains(NSEvent.mouseLocation)
        let needed = CompactBounce.needsGlobalPointerMonitor(
            expanded: model.expanded,
            bounced: model.compactBounced,
            intentActive: intent.entered != nil || intent.exited != nil,
            insideStage: insideStage
        )
        if needed && pointerMonitor == nil {
            pointerMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                           .leftMouseUp, .rightMouseUp, .otherMouseUp]
            ) { [weak self] _ in self?.trackPointer() }
        } else if !needed, let monitor = pointerMonitor {
            NSEvent.removeMonitor(monitor)
            pointerMonitor = nil
        }
    }
    func handleGlobalDrag(_ event: NSEvent) {
        if event.type == .leftMouseUp {
            dragCarriesFiles = false
            trackPointer()
            return
        }
        let pb = NSPasteboard(name: .drag)
        if pb.changeCount != dragPasteboardChange {
            dragPasteboardChange = pb.changeCount
            dragCarriesFiles = pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        }
        guard dragCarriesFiles else { return }
        if DragDropRules.isApproachingNotch(point: NSEvent.mouseLocation, notchRect: compactPillFrame(bounced: false)) {
            if model.tab != IslandTab.shelf.rawValue { model.selectTab(IslandTab.shelf.rawValue) }
            showUntil = Date().addingTimeInterval(0.6)
            if model.presentation != .full {
                setPresentation(.full)
                panel.orderFrontRegardless()
            }
        }
    }
    func setCompactBounce(_ bounced: Bool) {
        guard model.presentation == .compact, !model.transitioning, model.compactBounced != bounced else { return }
        if bounced { model.feedback(.control) }
        if prefs.motionDuration == 0 {
            model.compactBounced = bounced
        } else {
            withAnimation(.spring(response: bounced ? 0.32 : 0.26,
                                  dampingFraction: bounced ? 0.48 : 0.72)) {
                model.compactBounced = bounced
            }
        }
        activityPresenter.position(below: compactPillFrame(bounced: bounced))
    }
    func handleScroll(_ event: NSEvent) -> Bool {
        // The section gallery scrolls itself; a wheel there must never change
        // the volume or skip a track.
        guard !model.showingSections else { return false }
        guard event.window === panel, prefs.scrollVolume || prefs.swipeTracks else { return false }
        if model.presentation == .preview {
            guard !model.player.isEmpty else { return false }
        } else if model.presentation == .full {
            // The mixer owns the wheel over its rows: a scroll trims the channel
            // under the pointer and never the master volume. Between rows the
            // list keeps the event so it can scroll itself.
            if model.tab == IslandTab.mixer.rawValue {
                guard let move = PanelScroll.mixerAdjustment(hovered: model.hoveredMixerApp,
                                                             precise: event.hasPreciseScrollingDeltas,
                                                             delta: Double(event.scrollingDeltaY))
                else { return false }
                model.mixer.adjust(by: move.amount, for: move.id)
                return true
            }
            // Only the music body/footer, never tabs, notes, shelf or Settings.
            let distanceFromTop = panel.frame.height - event.locationInWindow.y
            guard PanelScroll.takesVolume(tab: model.tab), distanceFromTop >= model.topInset + 86 else { return false }
        } else if !prefs.compactGestures || !compactPillFrame(bounced: model.compactBounced).contains(NSEvent.mouseLocation) {
            return false
        }
        if event.phase.contains(.cancelled) { musicGesture.reset(); return true }
        let natural = event.isDirectionInvertedFromDevice ? -1.0 : 1.0
        let scale = event.hasPreciseScrollingDeltas ? 1.0 : 10.0
        let action = musicGesture.consume(dx: Double(event.scrollingDeltaX) * natural * scale,
                                          dy: Double(event.scrollingDeltaY) * natural * scale,
                                          began: event.phase.contains(.began),
                                          ended: event.phase.contains(.ended) || event.phase.contains(.cancelled),
                                          momentum: !event.momentumPhase.isEmpty,
                                          now: event.timestamp,
                                          sensitivity: prefs.gestureSensitivity,
                                          volumeEnabled: prefs.scrollVolume,
                                          tracksEnabled: prefs.swipeTracks,
                                          reverseVolume: prefs.reverseVolume,
                                          reverseTracks: prefs.reverseTracks)
        showUntil = Date().addingTimeInterval(1.2)
        switch action {
        case .volume(let delta):
            guard model.volumeAvailable else { model.showGestureHint("This output has fixed volume"); return true }
            model.setVolume(model.volume + delta)
            model.showGestureHint("Volume \(Int(model.volume))%")
        case .next, .previous:
            guard !model.player.isEmpty, !model.mediaError else { model.showGestureHint("Open Music to connect your player"); return true }
            let next = action == .next
            model.media(next ? "next track" : "previous track")
            model.showGestureHint(next ? "Next track" : "Previous track")
        case nil: break
        }
        return true
    }
    /// The tap exists only while the feature is on and macOS trusts Island. Trust can be revoked
    /// at any time, so a tap that silently stopped is torn down and retried.
    func syncSystemHUD() {
        model.syncBluetoothMonitoring()
        // Remember that trust was held once, so a rebuild that invalidates it can say so instead
        // of looking like a permission that was never given.
        if !prefs.accessibilityGrantedBefore && AXIsProcessTrusted() { prefs.accessibilityGrantedBefore = true }
        let trusted = AXIsProcessTrusted()
        // Recorded before the early return: a disabled feature is a state worth reporting, and a
        // report written only while the tap runs would leave the pane showing stale news.
        Diagnostics.shared.tap.configured = prefs.systemHUD
        Diagnostics.shared.tap.trusted = trusted
        Diagnostics.shared.tap.running = keyTap.running
        Diagnostics.shared.tap.enabled = keyTap.isEnabled
        guard prefs.systemHUD else { keyTap.stop(); return }
        // The port surviving says nothing: macOS disables a tap on a slow callback, on lock and
        // on user input, and a disabled tap never delivers another event, so it has to be asked.
        switch MediaKeyTapHealth.action(configured: prefs.systemHUD, trusted: trusted,
                                        running: keyTap.running, enabled: keyTap.isEnabled) {
        case .leave:
            return
        case .start:
            // The first build of the session. Not a fault, so the diagnostics counter stays quiet.
            _ = keyTap.start()
        case .revive:
            // A tap the system switched off is why a volume key can look dead until a restart, so
            // the repair is worth a line in the system log for the next time it happens.
            Self.log.notice("media key tap off; reviving (running: \(self.keyTap.running))")
            keyTap.revive()
            Diagnostics.shared.noteRevival()
        }
        Diagnostics.shared.tap.running = keyTap.running
        Diagnostics.shared.tap.enabled = keyTap.isEnabled
    }
    func syncGlobalHotKey() {
        globalHotKey.sync(GlobalShortcutSpec.resolve(prefs.globalShortcut))
    }
    func toggleViaShortcut() {
        let spec = GlobalShortcutSpec.resolve(prefs.globalShortcut)
        if GlobalShortcutSpec.shouldExpand(from: model.presentation) {
            if spec.opensClipboard {
                model.selectTab(IslandTab.clipboard.rawValue)
            }
            presentPanel(grace: true)
        } else if spec.opensClipboard && model.tab != IslandTab.clipboard.rawValue {
            model.selectTab(IslandTab.clipboard.rawValue)
            panel.makeKey()
        } else {
            collapse()
        }
    }
    /// Returning false passes the key to macOS, so an unsupported control never goes dead.
    func handleSystemKey(_ action: MediaKeyTap.Action) -> Bool {
        Diagnostics.shared.noteKey()
        switch action {
        case .volumeUp: return model.stepVolume(up: true)
        case .volumeDown: return model.stepVolume(up: false)
        case .mute: return model.toggleMuteWithHUD()
        case .brightnessUp: return prefs.hudBrightness && model.stepBrightness(up: true)
        case .brightnessDown: return prefs.hudBrightness && model.stepBrightness(up: false)
        }
    }
    /// Where an overlay hangs from: the island on this display when it is this display, otherwise
    /// the pill on the display the key belongs to.
    func hudAnchor(for kind: HUDKind) -> NSRect {
        var brightness = false
        if case .brightness = kind { brightness = true }
        let screens = NSScreen.screens.map(Self.info)
        let target = IslandSurfaces.hudScreen(point: NSEvent.mouseLocation, screens: screens,
                                              builtIn: builtInScreenID, brightness: brightness)
        guard let target, target != (screen.map(Self.id) ?? ""),
              let host = NSScreen.screens.first(where: { Self.id($0) == target }) else {
            return visibleFrame(presentation: model.presentation)
        }
        return IslandSurfaces.placement(Self.info(host), restingWidth: Self.restingWidth(for: host)).pill
    }

    @objc func show() { presentPanel(grace: true) }
    /// `grace` is for a show the pointer did not ask for by touching the notch —
    /// the menu bar, a reopen, a global shortcut. Those need a floor; a click
    /// does not, and the configured closing delay should be what you feel.
    func presentPanel(grace: Bool) {
        showUntil = Date().addingTimeInterval(PanelHold.afterShow(grace: grace, motion: prefs.motionDuration))
        setPresentation(.full); panel.orderFrontRegardless(); panel.makeKey(); trackPointer()
    }
    @objc func showPreview() {
        showUntil = Date().addingTimeInterval(1)
        setPresentation(.preview); panel.orderFrontRegardless(); trackPointer()
    }
    func collapse() { model.pinned = false; intent.suppressUntilExit = true; showUntil = .distantPast; setPresentation(.compact) }
    @objc func pin() { model.pinned.toggle(); if model.pinned { show() } }
    @objc func settings() {
        collapse()
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 640), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.title = "Island Settings"; window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model, prefs: prefs))
            window.center(); settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    /// Welcome on a fresh install, What's New once per version, nothing otherwise.
    func presentOnboardingIfNeeded() {
        let mode = OnboardingPlan.presentation(hasOnboarded: prefs.hasOnboarded,
                                               lastSeenVersion: prefs.lastWhatsNewVersion,
                                               currentVersion: AppInfo.version)
        guard mode != .none else { return }
        presentOnboarding(mode)
    }

    func presentOnboarding(_ mode: OnboardingPresentation) {
        if onboardingWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            onboardingWindow = window
        }
        let finish = { [weak self] in
            guard let self else { return }
            self.prefs.hasOnboarded = true
            self.prefs.lastWhatsNewVersion = AppInfo.version
            self.onboardingWindow?.close()
        }
        onboardingWindow?.contentView = NSHostingView(rootView: OnboardingView(model: model, prefs: prefs,
                                                                               mode: mode, onFinish: finish))
        onboardingWindow?.center()
        onboardingWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func checkForUpdates() {
        model.checkForUpdates(force: true)
        model.settingsSection = "About"
        settings()
    }
    @objc func showWelcome() { presentOnboarding(.welcome) }
    @objc func showWhatsNew() { presentOnboarding(.whatsNew) }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func screenChanged() { configureScreen() }
    func applicationDidBecomeActive(_ notification: Notification) {
        // Returning from System Settings must pick up a Calendar or Reminders grant without a relaunch.
        model.calendar.refreshAccess()
        model.reminderStore.refreshAccess()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    // MARK: - The one clock

    /// One timer for the whole app. `TickSchedule` decides which jobs a tick owes, so a job that
    /// wants 30 seconds costs nothing between ticks and nothing at all while the display sleeps.
    func startClock() {
        guard clock == nil else { return }
        let timer = Timer(timeInterval: TickSchedule.interval(.session), repeats: true) { [weak self] _ in
            self?.runDueJobs()
        }
        // A timer that may be a tenth of a second late lets the system batch wakeups with other work.
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
        observeDisplaySleep()
    }

    func stopClock() {
        clock?.invalidate()
        clock = nil
    }

    func runDueJobs() {
        let now = Date().timeIntervalSinceReferenceDate
        for job in schedule.due(now) {
            switch job {
            case .session: model.tick()
            case .hud: syncSystemHUD()
            case .clipboard: model.clipboard.capture()
            case .spectrum: model.spectrum.tick()
            case .bluetooth: model.bluetooth.pollIfRunning()
            case .weather: model.refreshWeather()
            }
        }
    }

    /// A sleeping display has nothing to draw and nobody to draw it for. Parking the clock is the
    /// difference between an app that wakes the machine five times a second all night and one that
    /// is actually asleep; on wake the first tick owes every job once.
    func observeDisplaySleep() {
        guard sleepObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            sleepObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.setDisplayAsleep(true)
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            sleepObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.setDisplayAsleep(false)
            })
        }
    }

    func setDisplayAsleep(_ asleep: Bool) {
        guard asleep != displayAsleep else { return }
        displayAsleep = asleep
        if asleep {
            schedule.sleep()
            stopClock()
            Self.log.notice("display asleep; clock parked")
        } else {
            schedule.wake(at: Date().timeIntervalSinceReferenceDate)
            startClock()
            // Everything that went stale while the lid was shut, in one pass.
            runDueJobs()
            Self.log.notice("display awake; clock resumed")
        }
    }

    func applicationWillTerminate(_ notification: Notification) { activityPresenter.dismiss(); hudPresenter.dismiss(); keyTap.stop(); globalHotKey.stop(); stopClock(); shelfPreview.close(); model.shutdown(); pointerWork?.cancel(); if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }; if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }; if let monitor { NSEvent.removeMonitor(monitor) } }
}

/// A pill on a display the panel is not on, and the geometry it was built for.
struct MirrorSurface {
    let panel: IslandPanel
    let placement: IslandPlacement
}

/// `IslandHostingView` narrows hit testing to the island's own rect; a mirror needs the same
/// treatment so the transparent stage around it stays click-through.
final class MirrorHostingView: NSHostingView<MirrorIslandView> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let mouse = NSEvent.mouseLocation
        if let panel = window as? IslandPanel, let rect = panel.hitTestScreenRect?(), !rect.contains(mouse) { return nil }
        return super.hitTest(point)
    }
}

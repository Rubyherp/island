import AppKit
import SwiftUI

@main
struct PanelLayoutTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "local.island.layout-tests.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let prefs = Preferences(store: store)
        assert(prefs.visibleTabs == [0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11], "Every section, Shots and System included, is visible on a fresh install")
        assert(prefs.tabOrder == [0, 1, 7, 8, 9, 10, 11, 4, 5, 6, 2], "Mixer, Clipboard, Downloads, Shots and System sit after Music, Tasks before Shelf")
        // HUD pack: bars carry levels, messages carry device/status text, warnings get their own tint.
        assert(HUDKind.volume(50, muted: false).showsBar && HUDKind.brightness(50).showsBar)
        assert(HUDKind.battery(42, charging: true).showsBar && HUDKind.battery(42, charging: false).level == 42)
        assert(HUDKind.batteryLow(8).warningColor != nil && HUDKind.batteryLow(19).warningColor != nil)
        let bluetoothHUD = HUDKind.message(title: "AirPods Pro", detail: "Connected · 77%", symbol: "airpodspro")
        assert(!bluetoothHUD.showsBar && bluetoothHUD.symbol == "airpodspro" && bluetoothHUD.title == "AirPods Pro")
        assert(HUDKind.volume(50, muted: false).displayDuration == 1.15 && HUDKind.battery(50, charging: true).displayDuration == 2.4)
        print("PASS: HUD kind levels, message layout, warning tint and display durations")
        prefs.hapticsEnabled = false
        prefs.beatReactive = false
        let model = IslandState(prefs: prefs)
        // The model no longer owns a timer: the app's single clock lives in AppDelegate and is not
        // started here, so nothing polls Music/Spotify behind the simulated state. The suite drives
        // tick() explicitly where it needs time to pass.
        let originalOutput = SystemAudio.device()
        let availableOutputs = SystemAudio.outputDevices()
        assert(Set(availableOutputs.map(\.id)).count == availableOutputs.count)
        assert(availableOutputs.allSatisfy { !$0.name.isEmpty && !$0.uid.hasPrefix("local.island.audio.") })
        assert(availableOutputs.filter { $0.symbol == "airpodspro" }.allSatisfy(\.isBluetooth),
               "AirPods routes must be flagged Bluetooth so the output card is suppressed")
        assert(!SystemAudio.selectOutput(0), "Disconnected/invalid devices must be rejected")
        assert(SystemAudio.device() == originalOutput, "A failed selection must preserve the audio route")
        if let originalOutput, availableOutputs.contains(where: { $0.id == originalOutput }) {
            assert(SystemAudio.selectOutput(originalOutput), "Selecting the current output must succeed")
            assert(SystemAudio.device() == originalOutput)
        }
        print("PASS: connected outputs: \(availableOutputs.map(\.name).joined(separator: ", ")); selection validation and unchanged current route")
        let panel = makeIslandPanel(model: model, prefs: prefs)
        defer { model.shutdown(); panel.close() }
        model.hasNotch = true
        model.compactWidth = 184
        let compact = NSRect(x: 180, y: 800, width: 184, height: 32)
        for screen in NSScreen.screens {
            let width = AppDelegate.restingWidth(for: screen)
            if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
                assert(width == right.minX - left.maxX, "Resting width must match the physical notch without extra padding")
            } else { assert(width == 192) }
            print("PASS: \(screen.localizedName) resting width \(width) points")
        }
        let expanded = NSRect(x: 32, y: 560, width: 480, height: 272)
        func drain(_ seconds: TimeInterval = 0.15) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            panel.contentView?.layoutSubtreeIfNeeded()
        }
        func verify(_ expected: NSRect, _ label: String) {
            let actual = panel.frame
            guard abs(actual.width - expected.width) < 0.5,
                  abs(actual.height - expected.height) < 0.5,
                  abs(actual.minY - expected.minY) < 0.5 else {
                fatalError("\(label): expected \(expected), received \(actual); content minimum \(panel.contentMinSize)")
            }
            assert(panel.contentMinSize == .zero, "Hosting layout must not install a content minimum")
        }
        func scrollViews(in view: NSView) -> [NSScrollView] {
            var found: [NSScrollView] = []
            if let scroll = view as? NSScrollView { found.append(scroll) }
            for child in view.subviews { found += scrollViews(in: child) }
            return found
        }
        func change(_ expandedState: Bool, animated: Bool) {
            model.expanded = expandedState
            model.contentVisible = expandedState
            let target = expandedState ? expanded : compact
            if animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.04
                    panel.animator().setFrame(target, display: true)
                }
            } else { panel.setFrame(target, display: true) }
            drain()
            if panel.frame != target {
                panel.setFrame(target, display: true)
                drain(0.02)
            }
            verify(target, expandedState ? "Expanded" : "Collapsed")
        }
        change(false, animated: false)
        for _ in 0..<8 { change(true, animated: true); change(false, animated: true) }
        // Publishing changes while collapsed must not grow the window again.
        model.tab = IslandTab.shelf.rawValue; model.battery = 57
        drain(); verify(compact, "Collapsed after state updates")
        // The Calendar and Weather tabs must lay out inside the same fixed body as the others.
        model.tab = IslandTab.calendar.rawValue
        change(true, animated: false)
        change(false, animated: false)
        model.tab = IslandTab.weather.rawValue
        change(true, animated: false)
        change(false, animated: false)
        model.tab = IslandTab.reminders.rawValue
        model.reminderAccess = .granted
        model.reminders = (0..<10).map {
            ReminderSnapshot(id: "scroll-\($0)", title: "Scrollable task \($0)", listName: "Reminders", listID: "reminders")
        }
        change(true, animated: false)
        let scrolls = scrollViews(in: panel.contentView!)
        guard let scroll = scrolls.first(where: { $0.documentView != nil }) else {
            fatalError("Tasks tab has no scroll view")
        }
        scroll.layoutSubtreeIfNeeded()
        let visibleHeight = scroll.contentView.bounds.height
        let documentHeight = scroll.documentView?.frame.height ?? 0
        assert(documentHeight > visibleHeight + 1,
               "Tasks list must scroll: document \(documentHeight)pt inside \(visibleHeight)pt")
        print("PASS: Tasks list scrolls with a ten-reminder backlog (\(Int(visibleHeight))pt viewport, \(Int(documentHeight))pt document)")
        change(false, animated: false)
        // A screen/settings reconfiguration can set a different compact geometry.
        model.topInset = 30; model.compactWidth = 192; model.hasNotch = false
        let changed = NSRect(x: 176, y: 802, width: 192, height: 30)
        panel.setFrame(changed, display: true)
        drain(); verify(changed, "Reconfigured compact panel")
        // Hover highlights immediately; a brief pass-through must not switch tabs. Both halves of that
        // rule are now observed on the armed work item instead of on a stopwatch: performing it is the
        // same event the scheduler would have fired, without letting the wait decide the verdict. The
        // old drained window was measured wrong under load — the loop overran the dwell, the item
        // fired by itself, and a "must not switch" case failed against a rule that had held.
        model.expanded = true; model.contentVisible = true; model.tab = 0
        // Both hover blocks refuse while a mouse button is physically down. That is the one guard
        // input this suite cannot set from code — a pointer held by the person or by another tool —
        // so wait for the release rather than let a correct refusal be read as a dwell failure.
        var pointerSpins = 0
        while NSEvent.pressedMouseButtons != 0 && pointerSpins < 100 { drain(0.05); pointerSpins += 1 }
        assert(NSEvent.pressedMouseButtons == 0, "Hover checks need the machine's pointer released")
        model.hoverTab(2, inside: true)
        assert(model.hoveredTab == 2 && model.tab == 0)
        // Passing straight through must retire the item, not merely outlive it; a cancelled item does
        // nothing when performed, which is what proves the exit disarmed it.
        let passedThrough = model.tabHoverWork
        model.hoverTab(2, inside: false)
        passedThrough?.perform()
        assert(model.tab == 0 && model.hoveredTab == nil, "A cancelled pass-through never selects the tab")
        // Staying for the 0.16s dwell is what selects, and firing the stored item is how that rule is
        // asserted — the scheduler's punctuality is not part of it.
        model.hoverTab(2, inside: true)
        model.tabHoverWork?.perform()
        assert(model.tab == 2, "A full dwell selects the hovered tab")
        prefs.hoverTabs = false
        let armedBefore = model.tabHoverWork
        model.hoverTab(0, inside: true)
        assert(model.hoveredTab == 0 && model.tab == 2, "Hover still highlights with hover-to-switch off")
        assert(model.tabHoverWork === armedBefore, "…and arms nothing for the tab it is over")
        armedBefore?.perform(); assert(model.tab == 2)
        model.selectTab(0); assert(model.tab == 0)
        // Preview expansion uses the same dwell and cancels on exit or presentation changes. Every
        // case here performs the stored work item by hand, because the outcome under test is the
        // block's own guard — not whether this machine serviced a deadline inside some wall-clock
        // window. Waiting instead made the suite assert "0 expansions" whenever the run loop was
        // starved: the block fired after the measurement, and the test blamed the rule for the load.
        var expansions = 0
        model.onExpand = { expansions += 1 }
        model.presentation = .preview; prefs.hoverTabs = true
        // The block's guard also requires a visible body. The tab-hover cases above happen to leave it
        // set, but this block's verdicts depend on it, so state it here rather than inherit it: a
        // refusal must only ever mean what these cases are testing.
        model.contentVisible = true
        model.hoverExpand(inside: true)
        assert(model.hoveredExpand && model.expandHoverWork != nil,
               "Hovering a preview control highlights at once and arms one pending expansion")
        // Releasing before the dwell must retire the armed item rather than merely outlive it, so keep
        // a reference and perform it: a cancelled item does nothing, which is the proof that the exit
        // disarmed the block instead of the block having nothing to do.
        let abandoned = model.expandHoverWork
        model.hoverExpand(inside: false)
        assert(model.expandHoverWork == nil && !model.hoveredExpand, "Leaving the control cancels the dwell")
        abandoned?.perform()
        assert(expansions == 0, "A cancelled dwell cannot expand the island")
        // A full dwell is the one case that expands, exactly once.
        model.hoverExpand(inside: true)
        let dwell = model.expandHoverWork
        dwell?.perform()
        // The queue still holds its own copy of that item; retire it so a later drain cannot count a
        // second expansion from work this line has already accounted for.
        dwell?.cancel()
        assert(expansions == 1, "A full dwell in preview expands the island exactly once")
        // Leaving the preview retires the hover that belonged to it, and the retired block stays inert.
        model.hoverExpand(inside: true)
        let leftPreview = model.expandHoverWork
        model.presentation = .compact; model.presentation = .preview
        assert(model.expandHoverWork == nil && !model.hoveredExpand, "A presentation change cancels the dwell")
        leftPreview?.perform()
        assert(expansions == 1)
        // Hover-to-open off arms nothing at all; a drag inside the panel arms the dwell and is refused.
        prefs.hoverTabs = false; model.hoverExpand(inside: true)
        assert(model.expandHoverWork == nil, "With hover-to-open off no expansion is armed")
        assert(expansions == 1)
        prefs.hoverTabs = true; model.interacting = true; model.hoverExpand(inside: true)
        model.expandHoverWork?.perform()
        assert(expansions == 1, "Hovering while dragging inside the panel must not expand it")
        model.interacting = false; model.cancelExpandHover(); model.onExpand = nil
        model.presentation = .full; prefs.hoverTabs = false
        prefs.hapticStyle = "Crisp"; prefs.reverseTracks = true; prefs.gestureSensitivity = 1.4; prefs.hoverBounce = true
        let restoredPreferences = Preferences(store: store)
        assert(restoredPreferences.hapticStyle == "Crisp" && restoredPreferences.reverseTracks && restoredPreferences.hoverBounce)
        prefs.hoverBounce = false
        assert(restoredPreferences.gestureSensitivity == 1.4 && !restoredPreferences.hapticsEnabled)
        assert(prefs.instantClose && prefs.closingDelay == 0 && prefs.transitionDuration(expanding: false) == 0)
        prefs.animationSpeed = 0.2
        assert(prefs.transitionDuration(expanding: true) == prefs.motionDuration)
        prefs.instantClose = false; prefs.closeDelay = 0.6
        assert(prefs.closingDelay == 0.6 && prefs.transitionDuration(expanding: false) == prefs.motionDuration)
        prefs.visualizerStyle = "Wave"
        prefs.updatePreset(1, name: "Writing", minutes: 35)
        let custom = Preferences(store: store)
        assert(custom.focusPresets[1].name == "Writing" && custom.focusPresets[1].minutes == 35)
        assert(custom.visualizerStyle == "Wave" && !custom.instantClose)
        model.resetTimer(custom.focusPresets[1].minutes)
        assert(model.session.duration == 35 * 60 && !model.session.running)
        // All visualizer styles must coexist with narrow hidden/expanded layouts.
        model.tab = 1; model.track = "A longer track title to check truncation"; model.playing = true
        for style in ["Bars", "Wave", "Dots", "Off"] {
            prefs.visualizerStyle = style
            change(true, animated: false)
            change(false, animated: false)
        }
        print("PASS: preset editing, persistence and selection; independent instant closing; visualizer layouts")
        model.hasNotch = true; model.nativeNotchWidth = 185; model.compactWidth = 257
        model.playing = true; model.expanded = false; model.contentVisible = false
        assert(model.showsCompactActivity)
        let activeNotch = NSRect(x: 150, y: 800, width: 257, height: 32)
        panel.setFrame(activeNotch, display: true); drain(); verify(activeNotch, "Active music wings")
        model.compactBounced = true
        let bouncedSize = CompactBounce.size(restingWidth: 257, topInset: 32, bounced: true)
        let bouncedNotch = NSRect(x: 150 - CompactBounce.widthDelta / 2, y: 800 - CompactBounce.heightDelta, width: bouncedSize.width, height: bouncedSize.height)
        panel.setFrame(bouncedNotch, display: true); drain(); verify(bouncedNotch, "Bounced compact notch")
        model.presentation = .full
        assert(!model.compactBounced, "Expanding clears the compact bounce state")
        model.presentation = .compact; model.contentVisible = false
        panel.setFrame(activeNotch, display: true); drain(); verify(activeNotch, "Returned to active music wings")
        prefs.compactActivity = false; assert(!model.showsCompactActivity)
        prefs.beatReactive = false
        let audioPrefs = Preferences(store: store)
        assert(!audioPrefs.compactActivity && !audioPrefs.beatReactive)
        print("PASS: active notch wings and audio/activity preference persistence")
        // Exercise all three real hosting layouts, including repeated preview/full transitions.
        model.topInset = 32; model.hasNotch = true; model.nativeNotchWidth = 185
        prefs.compactActivity = true
        model.session.reset(minutes: 25); model.session.toggle(now: Date())
        assert(model.playing && model.session.hasActivity && model.wingWidth == 52)
        model.compactWidth = 185 + model.wingWidth * 2
        for _ in 0..<4 {
            for mode in [IslandPresentation.compact, .preview, .full, .preview, .compact] {
                model.presentation = mode; model.contentVisible = mode != .compact
                let size: NSSize
                switch mode {
                case .compact: size = NSSize(width: 289, height: 32)
                case .preview: size = NSSize(width: prefs.previewWidth, height: 148)
                case .full: size = NSSize(width: prefs.fullWidth, height: 272)
                }
                let rect = NSRect(x: 400 - size.width / 2, y: 832 - size.height, width: size.width, height: size.height)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.03; panel.animator().setFrame(rect, display: true)
                }
                drain(0.08)
                if panel.frame != rect {
                    panel.setFrame(rect, display: true)
                    drain(0.02)
                }
                verify(rect, "Three-state transition \(mode)")
            }
        }
        prefs.controlOrder = QuickControl.normalizedOrder(["focus", "output", "volume"])
        prefs.hiddenControls = ["focus", "awake"]
        prefs.visibleTabs = [1, 2]; prefs.hoverPreview = false
        prefs.previewWidth = 320; prefs.fullWidth = 600
        let layoutPrefs = Preferences(store: store)
        assert(layoutPrefs.controls.map(\.rawValue) == ["output", "volume", "shortcuts"])
        assert(layoutPrefs.visibleTabs == [1, 2] && !layoutPrefs.hoverPreview)
        assert(layoutPrefs.previewWidth == 320 && layoutPrefs.fullWidth == 600)
        model.tab = 0
        assert(model.displayTabs == [1, 2], "A section outside the strip is never slotted into it")
        assert(!model.showsTabStrip, "No strip while a hidden section is open")
        model.selectTab(1); assert(model.displayTabs == [1, 2] && model.showsTabStrip)
        prefs.hiddenControls = []
        prefs.fullWidth = 480
        model.presentation = .full; model.contentVisible = true
        panel.setFrame(expanded, display: true); drain(); verify(expanded, "All six controls at minimum full width")
        model.presentation = .preview
        let narrowPreview = NSRect(x: 240, y: 684, width: 320, height: 148)
        panel.setFrame(narrowPreview, display: true); drain(); verify(narrowPreview, "Minimum preview width")
        let presenter = ActivityPresenter()
        let sampleCard = ActivityCard(kind: .output, title: "Sound output changed", detail: "Test output")
        presenter.show(sampleCard, below: expanded, color: prefs.color)
        drain(); assert(presenter.panel?.isVisible == true && presenter.panel?.frame.width == 332)
        presenter.position(below: compact)
        assert(presenter.panel?.frame.maxY == compact.minY - 8)
        drain(4.2); assert(presenter.panel == nil, "Activity cards must dismiss automatically")
        var cards = [ActivityCard]()
        model.onActivity = { cards.append($0) }
        prefs.activityCards = false
        model.emitActivity(ActivityCard(kind: .power, title: "Test", detail: "Test"))
        assert(cards.isEmpty && !Preferences(store: store).activityCards)
        prefs.activityCards = true
        prefs.sound = false
        model.session.reset(minutes: 1); model.session.deadline = Date().addingTimeInterval(-1)
        model.tick()
        assert(cards.count == 1 && cards[0].kind == .timer)
        model.tick(); assert(cards.count == 1, "A completed timer must notify only once")
        model.files = [URL(fileURLWithPath: "/private/tmp/island-test-missing")]
        model.shelfSelection = Set(model.files)
        assert(model.availableSelection().isEmpty)
        model.removeSelection(); assert(model.files.isEmpty && model.shelfSelection.isEmpty)
        print("PASS: activity settings, one-shot timer card, missing-file filtering and selection removal")
        // Calendar state drives the tab, the compact wing and a one-shot alert without EventKit.
        let calNow = Date()
        let design = CalendarEventSnapshot(id: "design", title: "Design review",
                                           start: calNow.addingTimeInterval(600),
                                           end: calNow.addingTimeInterval(2400),
                                           location: "Zoom", calendarName: "Work")
        let standup = CalendarEventSnapshot(id: "standup", title: "Standup",
                                            start: calNow.addingTimeInterval(2 * 3600),
                                            end: calNow.addingTimeInterval(2.5 * 3600),
                                            calendarName: "Work")
        let seminar = CalendarEventSnapshot(id: "seminar", title: "Seminar",
                                            start: calNow.addingTimeInterval(5 * 3600),
                                            end: calNow.addingTimeInterval(6 * 3600),
                                            calendarName: "NUS")
        model.calendarEvents = [seminar, design, standup]
        model.refreshCalendar(now: calNow)
        assert(model.upcomingEvents.map(\.id) == ["design", "standup", "seminar"])
        assert(model.nextEvent?.id == "design" && model.calendarBadge == "10m")
        model.playing = false; model.session.reset(minutes: 25); model.awakeUntil = nil
        assert(model.showsCalendarActivity && model.showsCompactActivity)
        prefs.calendarCompact = false
        assert(!model.showsCalendarActivity && !model.showsCompactActivity)
        prefs.calendarCompact = true
        var meetingCards = [ActivityCard]()
        model.onActivity = { meetingCards.append($0) }
        model.calendarAccess = .granted
        model.alertedEvents = []
        let imminent = Date().addingTimeInterval(240)
        model.calendarEvents = [CalendarEventSnapshot(id: "meeting", title: "Design review",
                                                      start: imminent, end: imminent.addingTimeInterval(1800),
                                                      calendarName: "Work", calendarID: "work",
                                                      url: URL(string: "https://zoom.us/j/999"))]
        model.tick()
        assert(meetingCards.count == 1 && meetingCards[0].kind == .calendar, "A ten-minute meeting card fires")
        assert(meetingCards[0].url?.host == "zoom.us" && meetingCards[0].detail.contains("Join"),
               "A meeting link turns the card into a Join action")
        model.tick()
        assert(meetingCards.count == 1, "The same meeting never alerts twice")
        print("PASS: calendar tab data, compact countdown, one-shot meeting alert and calendar preference")
        // Per-calendar toggles, duplicate invites and urgency over music.
        model.calendarInfo = [
            CalendarInfo(id: "work", title: "Work", colorHex: "#FF0000"),
            CalendarInfo(id: "birthdays", title: "Birthdays", source: "iCloud", isBirthday: true)
        ]
        prefs.store.set(false, forKey: "calendarDefaultsV1")
        prefs.hiddenCalendarIDs = []
        model.applyCalendarDefaultsIfNeeded()
        assert(prefs.hiddenCalendarIDs == ["birthdays"], "Birthdays start hidden")
        prefs.store.set(true, forKey: "calendarDefaultsV1")
        prefs.hiddenCalendarIDs = ["birthdays"]
        let workEvent = CalendarEventSnapshot(id: "work-event", title: "Design review",
                                              start: calNow.addingTimeInterval(600),
                                              end: calNow.addingTimeInterval(2400),
                                              calendarName: "Work", calendarID: "work")
        let birthdayEvent = CalendarEventSnapshot(id: "birthday-event", title: "Wei's birthday",
                                                  start: calNow.addingTimeInterval(600),
                                                  end: calNow.addingTimeInterval(2400),
                                                  calendarName: "Birthdays", calendarID: "birthdays")
        model.calendarEvents = [workEvent, birthdayEvent]
        model.refreshCalendar(now: calNow)
        assert(model.upcomingEvents.map(\.id) == ["work-event"], "Hidden calendars are filtered before the glance")
        prefs.hiddenCalendarIDs = []
        model.refreshCalendar(now: calNow)
        assert(model.upcomingEvents.count == 2)
        let duplicateWork = CalendarEventSnapshot(id: "work-dup", title: "Design review",
                                                  start: workEvent.start, end: workEvent.end,
                                                  location: "Zoom", calendarName: "Personal", calendarID: "personal",
                                                  url: URL(string: "https://zoom.us/j/9"))
        model.calendarEvents = [workEvent, duplicateWork]
        model.refreshCalendar(now: calNow)
        assert(model.upcomingEvents.count == 1 && model.upcomingEvents[0].id == "work-dup")
        assert(Preferences(store: store).hiddenCalendarIDs == [])
        let urgentEvent = CalendarEventSnapshot(id: "urgent", title: "Standup",
                                                start: Date().addingTimeInterval(4 * 60),
                                                end: Date().addingTimeInterval(34 * 60),
                                                calendarName: "Work", calendarID: "work")
        model.calendarEvents = [urgentEvent]
        model.refreshCalendar(now: Date())
        model.playing = true
        assert(model.calendarUrgent && model.compactSecondaryTab == IslandTab.calendar.rawValue,
               "An imminent meeting outranks music in the second wing")
        model.playing = false
        model.session.toggle(now: Date())
        assert(model.calendarUrgent && model.compactSecondaryTab == IslandTab.calendar.rawValue,
               "An imminent meeting also gets a wing while the focus timer runs")
        model.session.reset(minutes: 25)
        let farEvent = CalendarEventSnapshot(id: "far", title: "healthx",
                                             start: Date().addingTimeInterval(4 * 3600),
                                             end: Date().addingTimeInterval(6 * 3600),
                                             calendarName: "Work", calendarID: "work")
        model.calendarEvents = [farEvent]
        model.refreshCalendar(now: Date())
        assert(model.peekEvent?.id == "far" && model.nextEvent == nil && model.calendarBadge.isEmpty && !model.showsCalendarActivity,
               "The hover preview can show the next event before the notch countdown window")
        print("PASS: calendar filters, duplicate invites, urgency over music, preview look-ahead and hidden-calendar persistence")
        // Weather compact activity yields to an imminent calendar event.
        let weatherNow = WeatherSnapshot(
            city: "Singapore", timezone: "Asia/Singapore",
            current: .init(time: "2026-11-02T16:45", temperature: 30, apparent: 35,
                           humidity: 66, code: 1, isDay: true, wind: 1.9),
            hourly: [.init(time: "2026-11-02T17:00", temperature: 30, code: 1, precipitation: 0, isDay: true)],
            daily: [.init(date: "2026-11-02", code: 1, high: 31, low: 25, precipitation: 0)],
            fetchedAt: Date())
        model.calendarEvents = []
        model.refreshCalendar(now: Date())
        model.weather = weatherNow
        prefs.weatherCompact = true
        assert(model.showsWeatherActivity && model.idleTab == IslandTab.weather.rawValue && model.showsCompactActivity,
               "Weather appears in the idle compact notch")
        let soon = Date().addingTimeInterval(10 * 60)
        model.calendarEvents = [CalendarEventSnapshot(id: "soon", title: "Standup",
                                                      start: soon, end: soon.addingTimeInterval(1800),
                                                      calendarName: "Work", calendarID: "work")]
        model.refreshCalendar(now: Date())
        assert(!model.showsWeatherActivity && model.idleTab == IslandTab.calendar.rawValue,
               "A calendar countdown takes priority over the compact temperature")
        model.calendarEvents = []
        model.refreshCalendar(now: Date())
        model.weather = nil
        print("PASS: compact weather yields to calendar, then returns when the notch is idle")
        // An old preference domain grows Calendar and Weather once, beside each other.
        let legacySuite = "local.island.layout-legacy.\(UUID().uuidString)"
        let legacy = UserDefaults(suiteName: legacySuite)!
        legacy.set([0, 1, 2, 3], forKey: "visibleTabs")
        legacy.set([0, 1, 2, 3], forKey: "tabOrder")
        let migrated = Preferences(store: legacy)
        assert(migrated.visibleTabs == [0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11]
               && migrated.tabOrder == [0, 1, 7, 8, 9, 10, 11, 4, 5, 6, 2],
               "A legacy Space choice is dropped and the tabs added since join once on load")
        legacy.removePersistentDomain(forName: legacySuite)
        print("PASS: old tab preferences migrate Calendar, Weather and Tasks in once, without reordering the rest")
        // The gallery only scrolls once it has more tiles than the body fits, and the
        // arithmetic that decides it lives with the layout, not in the view.
        assert(CornerLayout.galleryHeight(tiles: 8) == 188, "Two rows of four fit the body")
        assert(!CornerLayout.galleryNeedsScrolling(tiles: 8))
        assert(CornerLayout.galleryHeight(tiles: 9) == 286, "A ninth tile starts a third row")
        assert(CornerLayout.galleryNeedsScrolling(tiles: 9),
               "With every section plus Arrange the gallery must scroll")
        assert(CornerLayout.galleryNeedsScrolling(tiles: IslandTab.all.count + 1),
               "…which is the shipped case, not a hypothetical one")
        assert(CornerLayout.galleryRows(tiles: 0) == 1 && CornerLayout.galleryRows(tiles: 4) == 1
               && CornerLayout.galleryRows(tiles: 5) == 2, "Rows round up")
        // Corner controls: the gallery dies with the panel, and the toggle persists.
        assert(prefs.cornerControls, "Corner controls are on for a fresh install")
        model.expanded = true
        model.showingSections = true
        model.expanded = false
        assert(!model.showingSections, "Collapsing the panel closes the gallery")
        model.showingSections = true
        model.selectTab(IslandTab.calendar.rawValue)
        assert(!model.showingSections, "Choosing a section closes the gallery")
        // Hiding tabs governs the strip only; the gallery always lists every section.
        prefs.visibleTabs = [1, 2]
        model.tab = 1
        assert(model.sectionGalleryTabs.count == IslandTab.allCases.count,
               "The gallery lists every section whatever the strip shows")
        assert(model.sectionGalleryTabs == prefs.tabOrder, "The gallery follows the user's section order")
        assert(!model.displayTabs.contains(IslandTab.focus.rawValue), "The strip still honours hidden tabs")
        // The tile is lit when Layout keeps the section, and hollow when it does
        // not — the gallery answers "which of these are on?" at a glance.
        let lit = model.sectionGalleryTabs.filter { prefs.visibleTabs.contains($0) }
        assert(lit == [1, 2], "Only the sections Layout keeps are lit")
        let hollow = model.sectionGalleryTabs.filter { !prefs.visibleTabs.contains($0) }
        assert(hollow.count == IslandTab.allCases.count - 2,
               "…and every switched-off section is still listed, just unlit")
        assert(model.showsTabStrip, "A visible section keeps its strip")
        model.tab = IslandTab.focus.rawValue
        assert(!model.showsTabStrip, "A hidden section opens without a strip and takes its room")
        // Changing a preference (e.g. switching Weather city or unit) while a section outside
        // visibleTabs is open must never kick the user back to visibleTabs.first.
        model.selectTab(IslandTab.weather.rawValue)
        prefs.weatherUnit = WeatherUnit.fahrenheit.rawValue
        prefs.weatherUnit = WeatherUnit.celsius.rawValue
        assert(model.tab == IslandTab.weather.rawValue, "Changing preferences inside a gallery-opened section keeps that section open")
        model.tab = IslandTab.focus.rawValue
        // Closing or quitting returns the panel to the section it starts on.
        assert(model.defaultTab == model.displayTabs.first, "The default section is the strip's first")
        model.showingSections = true
        model.resetToDefaultTab()
        assert(model.tab == model.defaultTab && !model.showingSections,
               "Resetting returns to the default section and closes the gallery")
        model.tab = 1
        prefs.visibleTabs = IslandTab.all
        prefs.cornerControls = false
        assert(!Preferences(store: prefs.store).cornerControls, "Turning corner controls off persists")
        prefs.cornerControls = true
        // A section shortcut is a toggle: the mixer circle puts you back where
        // you were instead of looking pressed and doing nothing.
        model.selectTab(IslandTab.calendar.rawValue)
        model.toggleSection(IslandTab.mixer.rawValue)
        assert(model.tab == IslandTab.mixer.rawValue, "The mixer circle opens the mixer")
        model.toggleSection(IslandTab.mixer.rawValue)
        assert(model.tab == IslandTab.calendar.rawValue, "Pressing it again returns to the section you left")
        model.toggleSection(IslandTab.mixer.rawValue)
        assert(model.tab == IslandTab.mixer.rawValue, "…and pressing it once more reopens the mixer")
        model.hoveredMixerApp = "com.example.player"
        model.selectTab(IslandTab.focus.rawValue)
        assert(model.hoveredMixerApp == nil, "Leaving the mixer forgets the row under the pointer")
        model.resetToDefaultTab()
        assert(model.tab == model.defaultTab)
        assert(model.tab != IslandTab.mixer.rawValue || model.defaultTab == IslandTab.mixer.rawValue)
        // Bluetooth polling runs when System HUDs or battery/Bluetooth battery indicators are enabled.
        prefs.showBattery = false
        prefs.showBluetoothBattery = false
        model.syncBluetoothMonitoring()
        assert(!model.bluetooth.isRunning, "Bluetooth polling stays off while System HUDs and battery indicators are off")
        prefs.systemHUD = true
        model.syncBluetoothMonitoring()
        assert(model.bluetooth.isRunning, "Enabling System HUDs starts Bluetooth monitoring")
        prefs.systemHUD = false
        model.syncBluetoothMonitoring()
        assert(!model.bluetooth.isRunning, "Turning off System HUDs stops Bluetooth monitoring")
        prefs.showBattery = true
        prefs.showBluetoothBattery = true
        model.syncBluetoothMonitoring()
        assert(!prefs.clipboardPaste && !prefs.downloadsAutoShelf && prefs.globalShortcut == GlobalShortcutSpec.off.rawValue)
        prefs.clipboardPaste = true
        prefs.downloadsAutoShelf = true
        prefs.globalShortcut = GlobalShortcutSpec.optionSpace.rawValue
        let reloadedShortcutPrefs = Preferences(store: prefs.store)
        assert(reloadedShortcutPrefs.clipboardPaste && reloadedShortcutPrefs.downloadsAutoShelf
               && reloadedShortcutPrefs.globalShortcut == GlobalShortcutSpec.optionSpace.rawValue,
               "Clipboard paste-on-click, downloads auto-shelf, and global shortcut persist")
        assert(ActivityCard(kind: .download, title: "Download complete", detail: "Archive.zip").symbol == "arrow.down.circle.fill")
        prefs.clipboardPaste = false
        prefs.downloadsAutoShelf = false
        prefs.globalShortcut = GlobalShortcutSpec.off.rawValue
        print("PASS: corner controls default on, gallery lists every section regardless of strip visibility, closes on collapse and selection, resets to the default section, toggle persists")
        print("PASS: a section shortcut toggles back to the section you came from")
        print("PASS: three display sizes, repeated transitions, simultaneous music/timer, hidden tabs and reordered control persistence")
        print("PASS: gesture and haptic preferences persist")
        print("PASS: tab hover highlight, dwell selection, exit cancellation, hover-off and click selection")
        print("PASS: actual NSPanel frame after 8 animated open/close cycles, state updates, zero-duration transitions, and screen geometry changes")
    }
}

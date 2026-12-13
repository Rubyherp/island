# Changelog

Notable changes, newest first. Versions follow [SemVer](https://semver.org) and the format is
based on [Keep a Changelog](https://keepachangelog.com). `scripts/release.sh` promotes the
Unreleased section and bumps the version in one step, so add entries here rather than rewriting
history.

Earlier releases are documented in the commit log.

## [Unreleased]

### Added

- **Calendar event context actions and 1-click Focus blocks.** Every Calendar row now includes a
  1-click Focus block timer button (sized to the event's duration or remaining minutes) and a
  right-click context menu to Join Meeting, Copy Meeting Link, Copy Event Summary, Start Focus
  Block, or Open in Calendar.

- **Music track and synchronized lyrics copy actions.** Right-clicking the now-playing header copies
  `Track — Artist` or toggles Queue/Lyrics; `LyricsView` adds a 1-click Copy All Lyrics header
  button and per-line context actions to Copy Lyric Line, Copy All Lyrics, or jump to that timestamp.

- **Weather saved-cities quick-switcher.** Searching and selecting cities in Settings → Weather
  keeps up to five saved locations; click or right-click the city name in the Weather tab to cycle
  or jump between saved cities without opening Settings.

- **Shots power actions, downsampled thumbnail cache, and Clipboard content filters.** Screenshot
  rows gain inline Add to Shelf, OCR checkmark feedback, Move to Trash, and a full context menu.
  `ClipboardThumb` decodes downsampled 96px thumbnails asynchronously via an in-memory cache, and
  Clipboard adds 1-click filter chips for Pinned, Links, and Images.

### Fixed

- **The Shelf reads newest first, so a new photo is where you look for it.** A picture snapped in
  Shots → Mirror, a screenshot added to the Shelf, and a download that just landed all went to the
  bottom of the list, below everything saved before them, so reaching one meant scrolling past the
  whole shelf. New entries now go on top and that order is what gets saved; a shelf written by an
  earlier build is turned over once on the first launch of this one. The order inside a single drop
  is untouched, and merging a selection into a PDF still puts the earliest file on page one.
- **Compact wing priority parity and resize hover dwell timing.** `CompactWingView` now drives both
  leading and trailing wings directly from `CompactWings` signals, and `trackPointer()` records
  hover entry/exit timestamps before deferring mid-animation resize transitions.

- **A watched window no longer captures at full rate for a panel that is not there.** Screen Watch
  kept its 10 fps `SCStream` running while the panel was compact, where nothing draws the frames;
  it now drops to 1 fps while collapsed and returns to 10 when the panel or its hover preview
  appears. Quitting stops the stream as well, instead of leaving a live capture behind.

- **The preview's music row stops rebuilding while paused.** Its 0.1-second timeline ran even with
  nothing playing, when the position is frozen and the lyric cannot change; it now ticks slowly
  until audio actually moves.

- **`publish.sh` refuses a build that is not the tagged commit.** It compared only the version
  string, so a build five commits past `v1.14.0` would have replaced that release's asset; it now
  requires the stamped `IslandCommit` to match the tag and rejects a dirty build, and replacing a
  published asset needs `--force`. `scripts/test-compile.sh` now typechecks the shipping
  configuration — the entry point was behind the `ISLAND_LAYOUT_TESTS` switch no suite compiled.

- **The system sampler samples what the panel can show.** With the panel closed it ran the whole
  machine — CPU, GPU registry, SMC temps and fans, Wi-Fi, disk, and a `proc_pid_rusage` for every
  process — once a second, and published the result into a view tree that was not on screen. A
  closed panel now samples every third tick and never walks the process table, which only the
  System section draws; opening the panel samples immediately. The Bluetooth profile sweep drops
  from every 30 s to every five minutes while the panel is shut, with an immediate sweep when it
  opens. `TelemetryCadence` and `BluetoothPollPlan` hold both policies under test.

## [1.14.0] — 2026-11-27

### Changed

- **One clock instead of five timers.** The session tick, the media-key watchdog, the clipboard poll,
  the Bluetooth poll, the weather refresh and the audio-spectrum refresh each ran their own `Timer`
  at their own cadence. They are now jobs on a single 1s clock: each keeps its own interval (1s,
  1.5s, 1s, 30s, 20min), a job that missed its slot runs **once** rather than once per interval, and
  the clock parks itself when the display sleeps and resumes with one catch-up pass on wake. A focus
  countdown or a weather refresh that came due while the lid was shut is correct on the first tick
  after it opens — the session reads its deadline, it does not count down per tick.

### Fixed

- **Hovering another display's island previews instead of throwing the panel open.** Every display
  already keeps an island, and touching one hands the panel over; the hover used to arrive at full
  size, so a pointer crossing the top edge of a second monitor opened the whole panel there. Hover
  now hands over the same preview the island itself shows, and a click still opens it. Volume and
  mute overlays follow the pointer's display, brightness stays on the built-in panel.

- **Smoother lyrics transitions, Shelf file persistence, and Focus label fitting.** Synced lyrics
  scroll and crossfade smoothly without layout jumps, Shelf items persist reliably across restarts
  without path truncation, and Focus action button labels never clip or wrap across state changes.

### Added

- **System telemetry inspector and per-process controls.** Clicking any telemetry pill (CPU, GPU,
  Memory, Thermal, Network, Disk, Battery) opens a two-column inspector drawer with copyable
  diagnostics, network interface/IP counters, and top processes. Each process row offers a menu and
  context actions to Activate, Reveal in Finder, Quit, Force Quit, or open Activity Monitor.

- **Screen Watch freeze, snapshots, and shared live OCR.** Screen Watch can now freeze the live
  frame in place, save a PNG snapshot straight to disk, or run Vision OCR on the current frame and
  copy the recognized text to the clipboard — sharing the same live OCR pipeline as Camera Mirror.

- **Shelf power actions and download archive extraction.** Shelf rows add 1-click Copy File, Quick
  Look (with arrow-key navigation), Reveal in Finder, and image OCR. Completed downloads detect
  archives (`.zip`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tar.xz`, `.tar`) for 1-click extraction
  alongside move-to-trash.

- **Smart auto-peek and interactive activity cards.** Upcoming video meetings automatically peek 2
  minutes before start with a 1-click **Join** pill, urgent calendar alerts outrank background
  music in the notch, audio route changes show Bluetooth battery levels, and sustained CPU or
  thermal spikes surface an **Inspect** card.

- **Focus soundscapes, daily streak, and Reminder filters.** Focus adds built-in ambient
  soundscapes, quick duration steppers, and a daily session/minute streak counter. Reminders gain
  priority badges (`!`, `!!`, `!!!`), list and due-date filter pills, and a 1-click button to launch
  a Focus session bound to any task.

- **Clipboard pin filter, text transforms, and Weather UV/sun details.** Clipboard adds a
  pinned-only filter pill (preserving pins when clearing history), quick text case/trim transforms,
  and automatic history capture for OCR results. Weather adds UV index, sunrise/sunset times, and
  wind unit helpers.

- **A Diagnostics pane that answers "why is it not working".** Settings → Diagnostics shows the
  media-key tap by name — off, no permission, not installed, interrupted, listening — instead of one
  green dot for five different states, counts how often macOS switched the tap off and Island put it
  back, names the last overlay and the display it was drawn on, and copies the lot as plain text.
  The tap is asked whether it is enabled, not whether its port exists, because those disagree
  exactly when the keys go quiet.

- **An island on every display.** A second monitor now keeps the same pill along its top; touching
  it hands the panel to that screen, and the display you left keeps its own pill. The pill is the
  same widget — artwork, timer, calendar, weather, downloads, mixer — because the wings were
  extracted once and both surfaces draw them. Volume overlays appear on the display under the
  pointer; brightness stays on the built-in panel, which is the only screen those keys can change.

- **A screenshot can be copied from the Shots section.** The button beside the eye copies the
  picture itself — PNG for fidelity, TIFF for the apps that still ask for it — so it pastes into a
  message or a document as an image rather than as a file path. The button ticks for a moment,
  because a copy is otherwise silent.

- **An About pane that knows what it is and what exists.** Settings → About shows the version, build
  and commit, and asks GitHub once a day whether a newer release exists. **Check for Updates…** in
  the menu bar runs it on demand and opens the pane. Drafts and prereleases are never offered, the
  request carries only `Island/<version>` as a user agent, and the switch turns the check off
  entirely.

- **`scripts/publish.sh`.** Packages the release build as a `ditto`d zip with a SHA-256 checksum
  and release notes cut from the changelog, then creates the GitHub release for the tag. It prints
  the Gatekeeper warning when the build is not notarized rather than pretending it is signed for
  the world.

- **The build names itself.** The menu bar menu opens with `Island 1.13.4 (23) · a1b2c3d`, the
  Settings sidebar footer shows the same, and `Island --version` prints it from a shell. The commit
  is baked into `Info.plist` by `scripts/build.sh`, and a tree with uncommitted changes says
  `-dirty` rather than pretending to be a release.

## [1.13.4] — 2026-11-08

### Added

- **A section for what you just captured.** The **Shots** tab lists the screenshots macOS saved —
  newest first, twenty-four of them, with the time, pixel size and file size — and one click opens
  the picture, the eye opens Quick Look, and the row drags out like a file. It reads the folder
  `com.apple.screencapture` actually names, so a location other than the Desktop is found rather
  than guessed, and it watches that folder so a new screenshot appears while the panel is open.
  Off until you press **Show my screenshots**, because reading a folder is your decision.

### Fixed

- **Volume and brightness could go dead until Island was restarted.** macOS switches an event tap
  off when the main thread stalls, when the screen locks, and on user input; the watchdog asked
  `running`, which only says a port exists, so a tap the system had disabled was never brought
  back and every key went past Island. It now asks `CGEvent.tapIsEnabled` and revives the tap,
  rebuilding it if the port has gone stale. Waking, unlocking and switching spaces re-arm it too,
  and a visible overlay is put back in front. A volume key also re-reads the output device before
  deciding it cannot act — a read that fails while AirPods connect used to leave the keys dead
  until the panel was opened.

## [1.13.3] — 2026-11-08

### Added

- **Quick-add understands how people actually say a date.** "this friday", "this weekend",
  "next weekend", "end of month", "in a week", "12th of December", "3.30pm", "0930", "eod",
  and a bare hour beside "at" or a day — "lunch at 3", "lunch tomorrow 3". A length of time
  sets the end too: "lunch 13:00 for 2 hours", "1pm for an hour".

- **A line can ask for a repeat.** "standup every monday" (or "weekdays", "every weekday",
  "every day", "every 2 weeks", "every month", "every monday to friday") writes an
  `EKRecurrenceRule` on the event or task, and the badge says it back — "Every weekday ·
  Mon 9:00 AM" — before Return. The first occurrence lands on a day the repeat names, so
  "weekdays 9am" said on a Saturday starts on Monday.

### Fixed

- **A date word could be left behind in the title.** "lunch this friday" made a reminder
  called "Lunch this", "standup every monday" one called "Standup every", and "this
  afternoon" one called "Lunch this". The words that described the date leave the title whole.
- **A list of days was half-read.** "lunch monday, wednesday and friday" titled itself
  "Lunch monday, wednesday and" and landed on Friday; with no "every" in front it is refused
  whole, and with one it repeats.
- **A date with no time read as overdue the moment the clock passed midnight.** An all-day
  item due today now says "Today" and stops counting as overdue until the day ends, which is
  what Reminders does.

## [1.13.2] — 2026-11-08

### Added

- **A run of days is one event.** "Lunch monday to friday" — or "monday-friday", "12 Dec to
  15 Dec", "Trip friday to monday" — creates one all-day event from the first day to the last,
  and the badge names both ends before Return. A time written alongside runs to that time on the
  last day, and a time range keeps both ends: "monday to thursday 13:00 to 15:00". Two days with
  no joining word between them still contradict each other and stay a title, and a task takes a
  span's first day — a task cannot run for five.

## [1.13.1] — 2026-11-08

### Added

- **An event can be created without leaving the notch.** A plus in the Calendar header opens one
  line: "Lunch friday 13:00 to 15:00" makes a timed event, "Trip 12 Dec" an all-day one, and a
  line with no date at all lands on the next full hour. A range sets both ends — `1pm-3pm`,
  `from 13:00 to 15:00`, `2-3pm` — and one that ends before it starts crosses midnight rather
  than being thrown away. The badge shows the date and the range before Return.

- **A task can be pushed later from its own row.** A clock on each row opens **In 2 hours**,
  **Tonight**, **Tomorrow morning**, **Next week**, and **Clear date** once there is one. Once
  20:00 has passed there is no evening left, so the item reads "Tomorrow evening" and lands
  tomorrow at 20:00 rather than dropping the task into the past, and every choice writes a time,
  so the row says when.

- **Quick-add reads weekdays and real dates.** "Standup wednesday at 3pm", "Renew 12 Dec",
  "Pay 12/12", "File 2026-12-12 3pm", "Call the 12th", "next friday" — a day and month in either
  order, with or without a year, and a month and day already behind us means next year. What it
  refuses is the point: a bare number, "Version 1.2.3", "Section 3-4" and a lone month all stay
  in the title instead of becoming a wrong date.

- **The collapsed notch's wings come from one table.** Every section's rank in the leading and
  trailing wing is a row in `CompactWings`, so adding a section is one row rather than four edits
  across three helpers. The spoken name is read from the same decision the click obeys, which
  fixes a Mixer or Downloads wing announcing "Open Island" to VoiceOver while it showed a level
  or a transfer.

### Fixed

- **"Tonight" meant two different things.** Typed into quick-add at nine in the evening it made a
  reminder that was due an hour earlier; picked from the reschedule menu it meant tomorrow
  evening. Both now use one cutoff — 20:00 itself, the hour the word points at — so at 19:31
  tonight is still tonight, and at 20:10 it is tomorrow's evening. A time written beside the word
  still decides for itself: "tonight 11pm" said at nine is tonight.

- **Both quick-add fields got twelve small things wrong, and the quiet ones cost a date.** A full
  stop defeated the whole tail, so "Send report tomorrow." had no date at all — and in the event
  field it fell through to the default hour, turning a precise line into a wrong appointment.
  "Renew Dec 12th" landed on 12 **November**. A range only counted at the very end of the line,
  so "13:00-15:00 tomorrow" became an all-day event titled with the range, and a range whose ends
  matched made a **24-hour** one. Punctuation is now read past, a range is found wherever it sits,
  ordinals work either side of a month, and a line that contradicts itself — "tomorrow friday",
  "tomorrow 3pm 5pm" — gets **no** date and stays a title, because picking one of two dates is how
  a reminder due Friday came to be called "tomorrow".

- **A calendar label could disagree with the event it described.** `relativeLabel` compared
  against the real clock instead of the time it was handed, so "Tomorrow" could flip to a
  countdown at midnight. It now counts day boundaries from the `now` it is given.

## [1.13.0] — 2026-11-08

### Added

- **Sound output, picked from the notch.** The full panel's output control names the current
  device and opens a four-device picker, with a gear that goes straight to Sound settings. The
  device's own symbol tells headphones from speakers before you read the name.

- **Playback that takes its colour from the cover.** The visualizer can tint itself with the
  current album artwork. Grey, near-black and near-white covers are rejected so the appearance
  accent stays in charge, and a vibrant one is lifted to read against the dark panel. On by
  default, with a switch in Settings → Visualizer.

- **A menu bar switch.** Settings → General can hide the Island icon without taking the panel
  with it, for anyone who only ever opens it from the notch or the global shortcut.

- **Links and colours in the clipboard.** A row that is a single `http`/`https` URL offers to
  open it, and a row that is a hex colour draws that colour as a swatch with its normalised
  value on hover. Both are read from the entry, never stored.

- **A finished download opens, or leaves, from its row.** `arrow.up.forward.square` opens the
  file in its own app and `airdrop` sends it on; both reuse the paths Reveal and the Shelf
  already used, so a file that has moved reports itself instead of failing quietly.

- **Clipboard pictures at full size, and out.** An image row gains an eye that opens the
  picture in the same preview window the Shelf uses, and the row is draggable, so a screenshot
  can go straight into Finder or Slack without being pasted first.

- **Undo a ticked reminder.** Completing one from the notch now offers `Completed “…” · Undo`
  in the Tasks header for five seconds. The tick only offers it when EventKit saved, so the
  button never appears over a failure.

- **Dates in quick-add.** Quick-add reads trailing date and time words — `today`, `tomorrow`,
  `tonight`, `5pm`, `5 pm`, `14:30`, `5:30pm` — in either order, so "Send report tomorrow 3pm"
  is a reminder called "Send report" due tomorrow at 15:00, with the due badge beside the
  field saying so before you press Return. A bare number stays a quantity, an impossible time
  stays in the title, and a day with no time leaves the hour unset.

- **A Downloads section.** Files a browser is still writing into `~/Downloads` are listed while they
  are in flight — final name, a bar, bytes, and the rate and time left when the size is known — and
  each row removes itself the moment the browser renames the file, so there is nothing to clear. The
  suffix does the work (`crdownload`, `download`, `part`, `opdownload`, `partial`), Safari's
  `.download` package reports the size it was promised, and the compact notch carries the leading
  transfer's percentage when nothing louder is showing. No permission is involved: it is the user's
  own folder, read through the public filesystem.

- **A first-run guide, and What's New after an update.** A fresh install opens four short pages: what
  Island is, the three ways to open the panel, every permission it can use with its live state and a
  button (all optional, none requested for you), and a checklist of which sections to keep in the
  strip. After that it only appears again when the version changes, with the release's highlights —
  once per version, never on a normal launch. **Welcome to Island** and **What's New** stay in the menu
  bar so both can be reread.

- **The section gallery answers “which of these are on?”** A section Layout keeps in the strip is
  drawn in your appearance colour — a wash behind the tile, an accent icon, a filled dot in the
  top-right corner — while a section switched off in Layout goes quieter in plain white with a hollow
  ring. One colour for every on tile, so the grid stays calm. Off is quieter, not unreadable: every
  tile keeps its icon above half-white, so no section looks like it failed to load. A hidden section
  is still listed and still opens; the current one keeps the stronger accent stroke, so “on” and
  “open” stay two different things.

- **The bottom-left circle is yours to point at a section.** It still collapses the panel by
  default, but **Settings → General → Bottom-left button** turns it into a shortcut to any section in
  your order — clipboard, tasks, weather, whatever the next thing you reach for is. It takes the
  section's own icon, says its name on hover, and lights up while that section is on screen.
  A retired or unknown section falls back to collapse rather than drawing a dead button.

- **Pictures in the clipboard.** An image on the pasteboard is now kept too: the PNG lives in
  `clipboard-images/` beside the history, the row shows a thumbnail and its pixel size, and
  clicking it puts a real PNG (and TIFF) back on the pasteboard so Paste works in Photos, Pages
  and Messages. The same picture twice is one row — dedupe is by SHA-256 of the bytes — and an
  image over 8 MB is skipped rather than saved. Deleting a row, clearing the history or letting an
  entry fall past the limit deletes its file, so the folder cannot grow without bound.

- **A mixer circle in the panel chrome.** The right edge now carries three circles — pin, mixer,
  settings — with the mixer one sitting midway between them rather than clustered under the pin.
  It opens the Mixer section straight from the panel and lights up while that section is on screen,
  so the mixer is one click away without going through the gallery. The circle is a slot like the
  others (`CornerSlot.middleTrailing`), so its position, hit target and the guarantee that the three
  never overlap are asserted in `test.sh`.

- `Tests/HUDTests.swift` and `scripts/test-hud.sh` cover the overlay: how a system-defined key
  event decodes, which events the tap swallows (a handled press **and** its release, so macOS 26
  cannot draw its stock bezel over ours), and every card's symbol, warning colour, duration and
  spoken label.

- **Clipboard.** A Clipboard section keeps what you copy: newest first, pinned entries at the top,
  click a row to put it back on the pasteboard, pin, delete, or clear the lot. Forty unpinned
  entries are kept at a time, pinned ones never fall off, and the same text copied twice moves up
  instead of duplicating. It is **off until you turn it on** — from the section itself or
  Settings → General — and the history is a JSON file in Application Support, read through the
  public pasteboard counter and sent nowhere. `Tests/ClipboardTests.swift` covers the rules against
  a private pasteboard: trimming and capping, dedupe, pins surviving a re-copy, the limit, the
  round trip, and that nothing is recorded while it is off.

- `Tests/AccessTests.swift` and `scripts/test-access.sh` pin the privacy-grant rules every service
  shares: how each EventKit status maps to a state (`writeOnly` and `restricted` are denials,
  because neither can be read), which action a button offers in each state, and that losing a
  grant clears the data loaded under it.

- `Tests/ShelfTests.swift` and `scripts/test-shelf.sh` cover what the shelf keeps: duplicate drops
  collapse, a hard link or symlink to a file already shelved is the same file, web and mail links
  are refused, a selection is split into files still on disk plus a count of the missing, and
  stored paths round-trip with spaces and non-Latin names. The rules moved into `ShelfRules`.

- `Tests/WeatherTests.swift` and `scripts/test-weather.sh` cover the Open-Meteo payloads: a full
  response, series of different lengths trimmed to the shortest, a missing or short chance-of-rain
  array, empty and mistyped responses, and geocoding that drops nameless and duplicate places.
  Decoding moved out of `WeatherClient` into `WeatherDecoding` so it can be tested without a request.

- `Tests/MixerTests.swift` and `scripts/test-mixer.sh`: level clamping, the full-is-untouched
  invariant across the whole slider, tap selection, JSON persistence including fractional levels
  and corrupt data, and the rebuild decisions that tear an engine down when nothing needs it.

- **A release path.** `build.sh` gained `ISLAND_BUILD_MODE=release`: a Developer ID signature, the
  hardened runtime with `Resources/Island.entitlements` (the Apple Events exception Music and
  Spotify control needs), and a timestamp — and it fails rather than quietly falling back to the
  local certificate. `scripts/notarize.sh` submits, waits, staples and asks Gatekeeper;
  `scripts/release.sh` uses both whenever a Developer ID is in the keychain. Setup in
  `docs/RELEASE.md`.

- **`scripts/verify-signing.sh`** reports what macOS actually sees: validity, authority, hardened
  runtime, the designated requirement, entitlements, Gatekeeper verdict. It fails when grants are
  keyed to the binary hash instead of the certificate, which is the silent case where a rebuild
  loses Calendar, Reminders and Automation.

- **Corner controls.** Four round buttons hang beside the expanded panel, one per corner, in a
  transparent margin the window reserves so the black shape keeps its width and the notch does not
  move. Top-left opens the section gallery — every tab at a readable size, in your order, whatever
  the strip is set to show — and turns into a back arrow while it is open; the other corners pin, collapse,
  and open Settings, replacing those header buttons. Off in **Settings → General → Corner controls**
  restores the old header and the narrower window. Escaping closes the gallery before it collapses
  the panel.

- **Reminders.** A Tasks tab reads incomplete Apple Reminders, puts today's tasks first, then
  older overdue and upcoming work, and lets you mark one complete from the notch. The list
  scrolls when there are more than three tasks. It never edits titles, due dates, or lists. The
  unified tab strip now migrates Tasks in beside Weather without reordering existing tabs.

- **Weather.** A Weather tab shows current conditions, the next four hours, and a three-day
  forecast for a city chosen in Settings. The collapsed notch carries the current temperature
  unless a calendar countdown needs the space. Precipitation chances appear under the hourly and
  daily icons, Celsius/Fahrenheit, cached last reading, and Open-Meteo as the only data source —
  no location permission and no account.

- **HUD pack.** Charging, on-battery, 20%/10% low-battery, and Bluetooth connect/disconnect
  overlays join volume, mute, and brightness. Bluetooth route changes collapse into one HUD
  instead of also posting a “Sound output changed” card, and a handled key's release is consumed
  so macOS 26 cannot draw its stock bezel from it. Battery and Bluetooth need no extra permission;
  Focus mode is deliberately not included because macOS gates it behind Full Disk Access or
  private DND APIs.

- **Calendar.** A read-only Calendar tab lists the next three events with their calendar colours,
  a countdown appears in the notch when an event is within the hour, and the hover preview shows
  the next event. Clicking an event opens that exact occurrence in Calendar; a configurable lead
  time controls the activity card, and events carrying a meeting link gain a Join button in the
  row, preview, and card. An imminent meeting also claims a compact wing while the focus timer
  runs. Duplicate invites collapse to one row, birthdays start hidden, and every calendar has a
  toggle in Settings. Calendar joins the tab strip between Music and Shelf; an existing tab order
  keeps its other tabs exactly where they were.

- **Open at login.** Settings → General → STARTUP writes a login item for this Mac, repaired at
  launch if the app has moved. Removable from System Settings → General → Login Items.

- `scripts/release.sh` bumps the version everywhere it lives (`version.env`, the bundle, the
  README badge), promotes this changelog section, then runs both test suites and a build before
  optionally committing and tagging.

- **Mixer.** A Mixer section lists the apps making sound, one row each: icon, name, a track with a
  round knob, and the level, with every column aligned so the faders line up down the list. A reset
  arrow appears on any row that is off 100%, and the notch shows a small fader glyph while a level
  is set. An app at 100% is never touched, so full volume is exactly what macOS plays; lowering one
  taps that app alone, mutes its own output and renders it back at the chosen level, with no audio
  driver or background service. Levels are remembered per app and reapplied when the app plays
  again. Needs macOS 14.4.

### Changed

- The media-key tap's press/release bookkeeping moved into `MediaKeyTracker` and its event decode
  into `MediaKeyDecoder`, so the rule that stops a duplicate bezel can be asserted without an
  event tap.

- Calendar and Reminders shared two copies of the same access state machine; they now share one
  (`AccessRules`) and a single `AccessState`. Behaviour is unchanged, except that a grant lost
  while Island is running clears the panel's data through the same rule for both.

- Installing no longer tells you to re-sign ad-hoc; that was undoing the stable identity and
  resetting permission grants on every rebuild.

- The Settings footer and the bundle now share one version source (`version.env`), so a release
  cannot leave the app reporting an older version than the build.

- The SYSTEM HUD card now distinguishes a permission that was never granted from one that a
  rebuild invalidated, instead of showing "Not granted" over a switch that is still on.

- **Layout reorders by dragging.** The quick-control list and the tab list in **Settings → Layout**
  no longer carry up and down arrows: each row has a handle, and the row follows the pointer and
  swaps with every neighbour it passes, so a long move is one gesture rather than five clicks. The
  list measures its own row height rather than assuming one. The switch beside the handle still
  toggles visibility, and Move up / Move down remain as accessibility actions for anyone who cannot
  drag.

### Fixed

- The section gallery stopped at two rows once Clipboard made nine sections: the ninth tile and
  Arrange sat below the body with no way to reach them. It now scrolls, with the system's overlay
  scroller for a hint, and the wheel over the gallery no longer falls through to the volume
  gesture. The rows-vs-body arithmetic lives in `CornerLayout` so a future section that overflows
  is a test failure rather than a clipped tile.

- The shelf could list one document twice when it was dropped twice through different names —
  a symlink, a hard link, or a differently-capitalised path — and deleting one row left the other
  pointing at a file that still existed. Files are now matched by identity, not by path alone.

- The Mixer's `hasLevels` never changed after launch, so lowering an app did not put the fader
  glyph in the compact notch until the next relaunch. It is now published with the rest of the
  mixer's state.

- Level bookkeeping moved into `MixerLevels`, so "full is no entry" is one rule in one place:
  storage and the engine can no longer disagree about when an app is tapped.

- **The wheel over a mixer row trims that channel.** Scrolling while the pointer is on a row moves
  that app's level — two points a notch, four at most per event, finer on a trackpad — instead of
  moving the system volume. Between rows the list keeps the scroll, and the master volume is only
  ever the wheel's business in the Music section.

- **The mixer circle toggles.** Pressing it while the Mixer is already on screen returns to the
  section you left it from, so a highlighted button is never a dead one. The bottom-left shortcut
  behaves the same way.

- **The closing delay was ignored whenever the panel was opened by a click.** Every click path — the
  compact activity, the preview's expand button, "Open full panel", a shelf drop — went through
  `show()`, which held the panel for a fixed two seconds before the close rules applied. A closing
  delay of 0.05s therefore behaved like 2s, which reads as the setting doing nothing. The hold now
  depends on why the panel opened: a click waits only for the open animation and then the configured
  delay governs; a show from the menu bar or a reopen keeps its floor so the panel cannot appear and
  vanish before the pointer reaches it. (`PanelHold.afterShow(grace:motion:)`, asserted.)

### Removed

- **Space.** The Space tab is gone, and the quick note it held goes with it. Keep Awake stays: its
  coffee-cup control in the strip is unchanged, as is the cup beside the notch while it runs.

## [1.12.0] — 2026-11-01

### Added

- **System HUD replacement.** Volume, mute, and brightness keys draw Island's own overlay under
  the notch instead of the stock macOS bezel. Island consumes the key and applies the change
  itself — Core Audio for volume and mute, DisplayServices for brightness — in the same
  sixteenth-of-the-range steps macOS uses. Keys it cannot act on pass straight through.
- **Automation access** shortcut in Settings → Now Playing, deep-linking to the Automation pane
  that Music and Spotify control actually needs.

### Changed

- The hover preview no longer buzzes: expansion haptics are reserved for the full panel.
- Overlays honour Reduce Motion; the HUD fade and bar tween are skipped rather than fixed.

### Fixed

- Accessibility status is re-checked every 1.5 seconds, so granting the permission takes effect
  without relaunching Island.

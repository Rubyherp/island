<p align="center">
  <img src="Assets/IslandIcon.png" width="128" alt="Island app icon">
</p>

<h1 align="center">Island</h1>

<p align="center"><strong>Your Mac's notch, actually useful.</strong><br>
What's playing, what's next, what the sky's doing, how loud, how bright, how long you've been
focused, and the files you're moving — all in the one strip of screen you never have to look away
from.</p>

<p align="center">
  <code>macOS 14+</code> · <code>Swift &amp; SwiftUI</code> · <code>No account</code> ·
  <code>No telemetry</code> · <code>No subscription</code> · <code>v1.12.0</code>
</p>

---

Island turns the camera housing on a modern MacBook — and the menu bar on any other display —
into a live surface for the things you touch constantly and look at rarely. Hover it for a
glance, click it for control, and get back to what you were doing. It is a single native app
with no helper daemons, no third-party dependencies, and nothing to sign in to.

## Why people keep it installed

- **One place for every player.** Apple Music, Spotify, and YouTube or YouTube Music in
  Firefox, with metadata, seeking, ±15-second jumps, artwork, and click-through to the exact
  source.
- **System HUDs that stop interrupting.** Volume, mute, brightness, battery, and Bluetooth draw a
  slim overlay under the notch instead of Apple's centre-screen bezel.
- **A focus timer where you already look.** Three presets you name yourself, pause and resume,
  completion sounds, and state that survives a restart.
- **What's next, without opening Calendar.** The next three events in the panel, a countdown
  beside the notch when a meeting is within the hour, and the next event in the hover preview.
  A nudge before it starts at your chosen lead time, with a Join button when the event carries a
  meeting link.
  Read-only, and only if you grant access.
- **The sky, without opening Weather.** Current conditions, the next four hours, and a three-day
  forecast for a city you choose. The compact notch shows the temperature when it is idle, and
  calendar countdowns take priority. Celsius or Fahrenheit, cached for when you go offline.
- **What's due, without opening Reminders.** Incomplete tasks with today's tasks first, then older
  overdue work, then upcoming dates and undated tasks. Scroll the list when more than three tasks
  are due. One checkmark ticks a task off; titles and due dates are never edited.
- **A shelf for the files in flight.** Drag a file at the notch, keep it there, drop it where
  it belongs later — with thumbnails, multi-select, Quick Look, and AirDrop.
- **Local by design.** No backend, no analytics, no account. Your settings, shelf paths, and timer
  state stay in a local preferences domain. Weather is the one deliberate network request: it sends
  the coordinates of the city you choose to Open-Meteo, never your device location. YouTube
  thumbnails are the only other image request.

## Everything it does

| Feature | What it does |
| --- | --- |
| Three display sizes | Compact activity indicators, a small hover preview, and a full panel. Idle width follows the physical notch. |
| Music | Apple Music, Spotify, and Firefox YouTube/YouTube Music playback, metadata, seeking, and ±15-second jumps. Native players also support shuffle and repeat. |
| Downloads | Transfers still in flight in `~/Downloads`, one row each: the file's final name, a bar, bytes, rate and time left when the browser reports a size. Chrome, Safari, Firefox, Edge and Opera partials are recognised by their suffix and clear themselves the moment the browser renames the file. No permission involved. |
| Mixer | A row per app that is making sound — icon, name, track, level, and a reset arrow once a row is off 100%. Per-app volume without an audio driver: an app at 100% is left exactly as macOS plays it; lowering one captures that app alone and renders it back at the level you set. Levels are remembered per app. Needs macOS 14.4. |
| Artwork and favourites | Apple Music album artwork and favourites; YouTube thumbnails. Click artwork, the title, or the player label to open the native app or exact Firefox tab. |
| Live visualizer | Bars, Wave, or Dots driven by actual player audio, including Firefox. Firefox capture includes all audible tabs. Silence stays still. |
| Volume and output | A volume slider, mute, and a native output-device picker in the preview and full panel. |
| System HUD | Volume, mute, brightness, battery, and Bluetooth draw Island's own overlay instead of the stock bezel. Volume, mute, and brightness keys need Accessibility; battery and Bluetooth do not. Brightness applies to the built-in display. |
| Activity cards | Temporary cards for charging when Island HUDs are off, audio output changes, completed focus sessions, and meetings at your chosen lead time. |
| Focus | Three editable timer presets, pause/resume, completion sounds, and saved timer state. Music and timer indicators can appear together. |
| Calendar | Read-only view of the next three events with calendar colours, a countdown in the notch for events within the hour, and the next event in the hover preview. Click an event to open that exact occurrence in Calendar; a configurable meeting alert can join a link when one exists. Birthdays start hidden; every calendar has a toggle. |
| Weather | Current conditions, the next four hours, and a three-day forecast for a city you choose. Temperature in the collapsed notch, precipitation chances, °C/°F, and a cached last reading when offline. |
| Reminders | The next incomplete tasks with today's tasks first, then older overdue work and upcoming or undated tasks. The list scrolls when there are more than three; one click marks a reminder complete. Titles, dates, and lists are never edited. |
| File shelf | File shortcuts with thumbnails, multiple selection, Quick Look previews, AirDrop, and drag-and-drop. |
| Customization | Reorder or hide quick controls, hide tabs, adjust panel widths, choose accents, and configure gestures, haptics, and animation timing. |
| Launch at login | Opens Island when you log in, through a login item you can also remove from System Settings → General → Login Items. |

## Requirements

macOS 14 or later, with Xcode and its command-line tools selected to build. The beat-reactive
visualizer needs 14.2; per-app volume needs 14.4, because that is where a muted process tap
exists. There are no
third-party packages to install. Island has been built and checked on an Apple Silicon Mac
running macOS 26; Intel Macs and earlier releases are untested. The audio-tap implementation
needs macOS 14.2 or later, but that alone does not establish compatibility for the whole app.

## Install

```sh
git clone https://github.com/Rubyherp/island.git
cd island
./scripts/build.sh /private/tmp/island-build/Island.app
```

Quit any running copy of Island before installing or replacing it:

```sh
mkdir -p "$HOME/Applications"
ditto --norsrc /private/tmp/island-build/Island.app "$HOME/Applications/Island.app"
xattr -cr "$HOME/Applications/Island.app"
./scripts/verify-signing.sh "$HOME/Applications/Island.app"
open "$HOME/Applications/Island.app"
```

**Do not re-sign the copy.** `build.sh` signs with a stable local certificate, and macOS remembers
Calendar, Reminders and Automation grants against that certificate — so they survive every rebuild.
Re-signing ad-hoc gives the binary a new hash on each build and silently drops those grants.
`verify-signing.sh` prints which of the two you have.

Local builds are not notarized for distribution; [docs/RELEASE.md](docs/RELEASE.md) covers the
Developer ID and notarization path. Building outside synced folders avoids Finder metadata that can
invalidate a signature. Without an output argument, `./scripts/build.sh` writes to `build/Island.app`.

It runs as a menu bar app: use the capsule icon to show the panel, open Settings, or quit.

The first launch opens a short guide — what Island is, the three ways in, which permissions it can
use (all optional, explained, with live state), and which sections to keep. After that the guide only
returns when the version changes, with that release's highlights. Both are in the menu bar under
**Welcome to Island** and **What's New** if you want them again.
**Settings → General → Open at login** starts it when you log in.

## Getting around

- Hover over the notch to open the mini preview. Hover over its expand button for 0.16 seconds,
  or click it, to open the full panel. Tabs use the same hover delay.
- Five round buttons hang beside the expanded panel: sections (top left), pin (top right),
  mixer (right, under the pin), collapse (bottom left), and Settings (bottom right). The
  top-left button opens the section gallery — every tab, in your order, regardless of which
  tabs the strip is set to show — and becomes a back arrow while it is open. The mixer button
  jumps straight to the Mixer section and lights up while it is on screen. The bottom-left one
  collapses the panel unless you point it at a section under **Settings → General →
  Bottom-left button**, in which case it opens that section and highlights while you are there.
  **Settings → General → Corner controls** turns them all off and restores the header buttons.
- Click **Pin** to keep the panel open. The chevron or Escape collapses it. Instant closing is
  on by default; both delays are adjustable in Settings.
- The preview includes time, battery, music controls, a favourite star, volume, and the output
  picker. Preview and full-panel widths are independently adjustable in **Settings → Layout**.
- The Calendar tab shows the next three events. When nothing is playing and an event is within
  the hour, the collapsed notch shows a calendar icon and a countdown; the hover preview shows the
  next event regardless of distance. Click an event row to open that exact occurrence in Calendar.
  Within fifteen minutes of an event that carries a meeting link, its row, preview, and activity
  card offer **Join**. **Settings → Calendar** controls the glance, meeting alert lead, and which
  calendars appear.
- The Weather tab shows current conditions, four hours, and three days for the city in
  **Settings → Weather**. The temperature appears beside the collapsed notch when it is idle;
  an imminent calendar event takes that space instead. Precipitation chances sit under the
  hourly and daily icons when there is a chance. Units and the city are changed in the same pane.
- The Tasks tab shows the next incomplete reminders: today's tasks first, then older overdue
  work, then upcoming and undated tasks. It scrolls when there are more than three; the small
  down chevron beside **Open Reminders** means there is more below. Click the circle to mark one
  complete, or the title to open Reminders. **Settings → Reminders** controls access; the tab
  never edits titles, due dates, or lists.
- Scroll vertically over the music area to change volume; swipe right or left for next and
  previous. Sensitivity, direction, compact-view gestures, and haptics are all configurable.
- In the shelf, double-click to open, single-click to select, Command-click to add or remove,
  Shift-click for a range, Command-A for everything. Space or **Preview** opens Quick Look.
  AirDrop opens the native sharing picker so you choose the recipient.
- Removing a shelf shortcut never deletes the original file. The arrow opens the original; the
  magnifying glass reveals it in Finder.
- Activity cards dismiss after four seconds, stay while hovered, and open the relevant controls
  when clicked. Preview or disable them in **Settings → General**.

Keyboard commands apply while Island has keyboard focus — they are deliberately not global
shortcuts:

| Shortcut | Action |
| --- | --- |
| Command-I | Open full panel |
| Command-P | Open mini preview |
| Command-Shift-P | Pin/unpin |
| Command-comma | Open Settings |
| Escape | Close preview or collapse Island, depending on focus |

The customizable quick-control strip holds volume, output, Focus, Keep Awake, and an optional
named Apple Shortcut. Shortcuts run only when their button is clicked. Keep Awake
prevents idle display sleep, ends when Island quits, and does not override closing the lid or
sleeping the Mac yourself.

## Music

| Capability | Apple Music | Spotify | YouTube / YouTube Music in Firefox |
| --- | --- | --- | --- |
| Metadata and play/pause | Supported | Implemented; needs further live testing | Companion extension required |
| Seek and ±15-second jumps | When the track allows it | Depends on playback context | Videos with a finite duration |
| Previous / next | Supported | Supported | When the website provides the controls |
| Shuffle / repeat | Shuffle; repeat off / all / one | Shuffle; repeat off / all | Use the website |
| Artwork | Locally supplied album artwork | App icon | Thumbnail fetched from YouTube |
| Favourite star | Reads and toggles the current track's favourite state | Not supported | Use the website |
| Beat-reactive visualizer | App audio | App audio | All audible Firefox tabs, including private tabs |
| Open source | Opens Music | Opens Spotify | Activates the exact browser tab |

Automatic selection prefers an actively playing Firefox YouTube tab, then Spotify when both
native apps are open. Pin a preferred player in **Settings → Now Playing**. Seeking and
favourites check track identity before applying changes, so an intervening song change cannot
affect the wrong track.

## Permissions, plainly

Island asks for exactly five things, each tied to one feature, each skippable:

| Permission | Needed for | Without it |
| --- | --- | --- |
| Automation | Reading and controlling Music or Spotify | Playback shows as unavailable; everything else works |
| Audio recording | The beat-reactive visualizer and per-app volume | Visualizer stays still; the Mixer cannot capture an app |
| Accessibility | Replacing the system volume and brightness HUDs | macOS keeps its own bezel |
| Calendar | The Calendar tab, its notch and preview countdown, and meeting alerts | Calendar features stay off; everything else works |
| Reminders | The Tasks tab, backed by Apple Reminders, and ticking a task complete | Reminders features stay off; everything else works |

**Settings → Now Playing → Automation access**, **Settings → Appearance → System HUD**,
**Settings → Calendar**, and **Settings → Reminders** each open the matching pane in Privacy &
Security, so nothing has to be hunted for. Gestures, haptics, and the shelf need no permission at
all. Weather is not a permission either: it uses the network, not your location — the city is
typed in Settings.

## System HUD

Island can replace the stock macOS volume and brightness bezel and add its own overlays for
charging, low battery, and Bluetooth devices. It is off by default: turn it on in
**Settings → Appearance → System HUD**.

Intercepting the volume and brightness keys needs **Accessibility** access, because consuming a
key event is the only way to stop macOS drawing its own HUD. Without the grant, Island leaves the
keys alone and macOS keeps its HUD — nothing breaks, the feature simply stays dormant.

With the HUD on, Island applies the change itself rather than forwarding the key: volume and
mute through Core Audio, brightness through the DisplayServices framework. Both move in the
same sixteen steps macOS uses, and holding a key repeats. Keys Island cannot act on — media
playback keys, or brightness on a display that reports no writable brightness — pass straight
through, so no control goes dead.

Brightness covers the built-in display; external monitors keep their own hardware controls.
Battery and Bluetooth use the same overlay but need no permission: battery comes from
`IOPowerSources`, Bluetooth device names and levels from `system_profiler`. Low battery warns at
20% and 10% once per discharge cycle; charging resets the warning ladder. A Bluetooth audio route
change shows one Bluetooth HUD instead of also posting a second “Sound output changed” card, and
Island consumes the release of a media key it handled as well as the press, so macOS cannot draw
its stock bezel from the release.
DisplayServices is a private framework, so a later macOS release could change it. If that
happens Island reports brightness as unavailable and leaves those keys to macOS.

The overlay sits under the notch, ignores the pointer entirely so it cannot block the panel, a
shelf drag, or Quick Look, dismisses itself after about a second, follows your accent colour,
and respects Reduce Motion.

## YouTube and YouTube Music in Firefox

Island ships a local companion extension for `www.youtube.com` and `music.youtube.com`. It
supports title and channel, thumbnail, play/pause, seeking, previous/next when the website
provides those controls, and clicking the artwork to activate the exact browser tab. Live
streams without a finite duration cannot be scrubbed. Favourites and shuffle/repeat are not
supported; use YouTube for those.

The visualizer captures Firefox app audio while selected browser media is playing, including
sound from other Firefox tabs (and private tabs if audible). It excludes other apps and the
microphone, analyses in memory, and never saves anything.

1. Build and install Island as above, then run `./scripts/install-firefox.sh`.
2. In Firefox open `about:debugging#/runtime/this-firefox`.
3. Choose **Load Temporary Add-on…** and select `Browser/Firefox/manifest.json`.
4. Reload an existing YouTube/YouTube Music tab, then play a video.
5. For visualization, enable **Settings → Now Playing → Beat-reactive audio**, choose Bars,
   Wave, or Dots, and allow macOS audio recording if asked. If it stays still, click **Retry**;
   Reduce Motion also disables capture.

The installer defaults to `~/Applications/Island.app`; pass a path if you installed elsewhere.
The native helper is bundled with Island, so there is no separate Python or Node runtime. No
localhost server is involved: metadata and short-lived commands pass through a user-private
directory in `~/Library/Caches/local.island.desktop/Firefox`, and the helper removes them when
Firefox disconnects. The extension runs only on those two hosts, excludes private windows, and
reads no cookies, history, microphone, or audio samples. Closed or disconnected tabs expire
within seconds; with multiple tabs, the most recently started playing one wins.

**Temporary add-ons are removed when Firefox restarts** — repeat step 3 afterwards. A permanent
standard-Firefox installation needs Mozilla signing, which this development build does not
have; see [Mozilla's temporary installation guide](https://extensionworkshop.com/documentation/develop/temporary-installation-in-firefox/).
To disconnect, remove the add-on and delete
`~/Library/Application Support/Mozilla/NativeMessagingHosts/local.island.firefox.json`.

## Your data stays yours

Preferences, shelf paths, and timer state live in the `local.island.desktop` UserDefaults domain. Shelf entries refer to your original files — they are never copied.

Island has no backend and no analytics. When Firefox playback is displayed, Island downloads
that video's thumbnail from `i.ytimg.com` by video ID. Music apps, user-invoked Shortcuts, and
macOS sharing services manage their own connections, and AirDrop sends only when you choose to
share through the system interface. Audio is analysed in memory and never written to disk or
uploaded. Calendar access, when granted, is read-only: event titles, times, locations, calendar
names and colours, and structured event links are read through EventKit to draw the tab,
countdown, preview, and meeting alert. Nothing is written back, and no event data leaves the Mac.

Weather is fetched from [Open-Meteo](https://open-meteo.com/) using only the latitude and
longitude of the city you choose; the city name and coordinates live in the same local
preferences domain. Island never asks for or reads your device location, and the last successful
forecast is cached locally so the tab can show it when the network is unavailable. No weather
data is sent anywhere else.

Reminders are read through EventKit when you grant access. Island reads incomplete reminder
titles, due dates, and list names to draw the Tasks tab. Ticking one off sets only its completed
state and completion date; Island never edits titles, due dates, or lists. No reminder data leaves
the Mac.

## Development and checks

```sh
./scripts/test.sh
./scripts/test-layout.sh
./scripts/test-mixer.sh
./scripts/test-weather.sh
./scripts/test-shelf.sh
./scripts/test-access.sh
./scripts/test-hud.sh
./scripts/test-clipboard.sh
./scripts/test-clipboard-images.sh
./scripts/test-downloads.sh
./scripts/build.sh /private/tmp/island-build/Island.app

# Optional Firefox checks (Node.js and Python 3 are test-only dependencies):
node Tests/FirefoxTests.js
python3 Tests/FirefoxHostTests.py /private/tmp/island-build/Island.app/Contents/MacOS/IslandBrowserHost
xcrun swiftc -module-cache-path build/ModuleCache Sources/AudioSpectrum.swift Sources/SpectrumAnalyzer.swift Tests/FirefoxAudioTests.swift -o /private/tmp/island-firefox-audio-tests -framework AppKit -framework CoreAudio -framework Accelerate
/private/tmp/island-firefox-audio-tests
```

Core tests cover timing, media metadata, favourite-state parsing, gesture thresholds, hover
behavior, focus-session persistence, spectrum analysis, system-HUD key stepping, expansion
haptics, shelf selection, calendar ordering, countdowns, duplicate detection, and alert
deduplication. Native layout checks exercise real NSPanel resizing,
compact/preview/full transitions, preference persistence, audio-route validation, activity-card
dismissal, and missing-file handling; they need a logged-in macOS desktop session.

Firefox checks cover tab selection, private-window exclusion from metadata, stale-track command
rejection, exact-tab activation, native message framing, local command delivery, and disconnect
cleanup. The audio check verifies process selection and disabled/paused silence; it does not
prove live audio capture. Live checks have covered Apple Music metadata and artwork, seeking,
favourite-state display, volume gestures, the output picker, shelf Quick Look, and the AirDrop
picker. Cross-device AirDrop delivery, Spotify-specific controls, favourite mutations, and file
dragging still want wider real-world testing, and physical haptics can only be judged on the
trackpad itself.

```text
Sources/       SwiftUI views, AppKit panels, state, and system integrations
Browser/       Firefox extension and bundled native messaging helper
Tests/         Core, native layout, and Firefox integration checks
Assets/        App icon, source artwork, and generation prompt
scripts/       Build, test, Firefox setup, and icon-generation scripts
```

Run `./scripts/build-icon.sh` to regenerate the bundled `.icns` from the source artwork.
Generated builds and caches are ignored by Git.

## What's not here yet

Island does not show Focus mode changes: macOS exposes the state only through Full Disk Access or
private DND APIs, and Island asks for neither. Island also does not mirror other apps'
notifications, place widgets on the lock screen, or write to your calendar. Global keyboard
shortcuts are not built in, and Spotify favourites and Spotify album artwork are not supported.
Where a player cannot do something, Island says so rather than pretending.
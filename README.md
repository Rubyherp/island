# Island

<img src="Assets/IslandIcon.png" width="112" alt="Island app icon">

A local macOS notch companion for music, quick controls, focus sessions, and files. Built with SwiftUI and AppKit, with an original interface inspired by Dynamic Island on iPhone and notch utilities on Mac.

**Current version: 1.12.0.** Works on displays with or without a notch.

## Features

| Feature | What it does |
| --- | --- |
| Three display sizes | Compact activity indicators, a small hover preview, and a full panel. Idle width follows the physical notch. |
| Music | Apple Music, Spotify, and Firefox YouTube/YouTube Music playback, metadata, seeking, and ±15-second jumps. Native players also support shuffle and repeat. |
| Artwork and favourites | Apple Music album artwork and favourites; YouTube thumbnails. Click artwork, the title, or the player label to open the native app or exact Firefox tab. |
| Live visualizer | Bars, Wave, or Dots driven by actual player audio, including Firefox. Firefox capture includes all audible tabs. Silence stays still. |
| Volume and output | A volume slider, mute, and a native output-device picker in the preview and full panel. |
| System HUD | Volume, mute, and brightness keys draw Island’s own overlay instead of the stock bezel. Needs Accessibility access; brightness applies to the built-in display. |
| Activity cards | Temporary cards for power-source changes, audio output changes, and completed focus sessions. |
| Focus | Three editable timer presets, pause/resume, completion sounds, and saved timer state. Music and timer indicators can appear together. |
| File shelf | File shortcuts with thumbnails, multiple selection, Quick Look previews, AirDrop, and drag-and-drop. |
| Space | A saved quick note and a temporary Keep Awake timer. |
| Customization | Reorder or hide quick controls, hide tabs, adjust panel widths, choose accents, and configure gestures, haptics, and animation timing. |

## Build and install

You need macOS and Xcode with its command-line tools selected. There are no third-party packages to install.

The app has been built and checked on an Apple Silicon Mac running macOS 26. The scripts use the installed Swift compiler and its default deployment target. Compatibility with Intel Macs or earlier macOS versions has not been verified. The audio-tap implementation requires macOS 14.2 or later, but that alone does not establish compatibility for the whole app.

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
codesign --force --sign - "$HOME/Applications/Island.app"
codesign --verify --deep --strict "$HOME/Applications/Island.app"
open "$HOME/Applications/Island.app"
```

The app is ad-hoc signed for local use, not notarized for distribution. Building outside synced folders avoids Finder metadata that can invalidate a signature. Without an output argument, `./scripts/build.sh` writes to `build/Island.app`.

Island runs as a menu bar app. Use its capsule icon to show the panel, open Settings, or quit. Launch at login is not currently configured by the app.

## Everyday use

- Hover over the notch to open the mini preview. Hover over its expand button for 0.16 seconds, or click it, to open the full panel. Tabs use the same hover delay.
- Click **Pin** to keep the panel open. The chevron or Escape collapses it. Instant closing is enabled by default; opening and closing behavior can be adjusted in Settings.
- The preview includes time, battery, music controls, a favourite star, volume, and the output picker. Preview and full-panel widths are independently adjustable in **Settings → Layout**.
- Scroll vertically over the music area to change volume; swipe right/left for next/previous track. Configure sensitivity, direction, compact-view gestures, and haptic feedback in Settings.
- In the shelf, double-click a file or folder to open it. Single-click to select, Command-click to add/remove individual selections, or Shift-click for a range. Command-A selects all while the shelf has focus. Press Space or click **Preview** to open Quick Look; Space/Escape closes it. AirDrop opens the native sharing picker for you to choose a recipient.
- Removing a shelf shortcut does not delete the original file. If the original moves, add it again. The arrow button opens the original; the magnifying glass reveals it in Finder.
- Activity cards dismiss after four seconds, stay visible while hovered, and open the relevant controls when clicked. Preview or disable them in **Settings → General**.

Keyboard commands apply while Island receives keyboard input; they are not global shortcuts:

| Shortcut | Action |
| --- | --- |
| Command-I | Open full panel |
| Command-P | Open mini preview |
| Command-Shift-P | Pin/unpin |
| Command-comma | Open Settings |
| Escape | Close preview or collapse Island, depending on focus |

The customizable quick-control strip includes volume, output, Focus, Keep Awake, notes, and an optional named Apple Shortcut. Shortcuts run only when their button is clicked. Keep Awake prevents idle display sleep, ends when Island quits, and does not override closing the lid or manually sleeping the Mac.

## Music support and permissions

| Capability | Apple Music | Spotify | YouTube / YouTube Music in Firefox |
| --- | --- | --- | --- |
| Metadata and play/pause | Supported | Implemented; needs further live testing | Companion extension required |
| Seek and ±15-second jumps | When the track allows it | Depends on playback context | Videos with a finite duration |
| Previous / next | Supported | Supported | When the website provides the controls |
| Shuffle / repeat | Shuffle; repeat off / all / one | Shuffle; repeat off / all | Use the website |
| Artwork | Locally supplied album artwork | App icon | Thumbnail fetched from YouTube |
| Favourite star | Reads and toggles the current track’s favourite state | Not supported | Use the website |
| Beat-reactive visualizer | App audio | App audio | All audible Firefox tabs, including private tabs |
| Open source | Opens Music | Opens Spotify | Activates the exact browser tab |

Automatic player selection prefers an actively playing Firefox YouTube tab, then Spotify when both native apps are open. Choose a preferred player in **Settings → Now Playing**. Firefox requires the companion extension described below. Seeking and favourites check track identity before applying changes so an intervening song change cannot affect the wrong track.

macOS may request **Automation** permission to read and control Music or Spotify. **Settings → Now Playing → Automation access** reopens that pane if playback reports an unavailable player. The beat-reactive visualizer also needs **audio-recording** permission. It uses a private, unmuted [Core Audio process tap](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps) for the selected player, not the microphone. Check the capture status and **Retry** in Settings → Now Playing if the visualizer stays still.

Audio samples are analyzed in memory and are not saved or uploaded. Capture stops when playback pauses, beat reaction is disabled, the visualizer is Off, or Reduce Motion is enabled. Protected playback may withhold audio. Some tracks, streams, and output devices do not support seeking or software volume; unavailable controls remain disabled or report an unavailable-control hint.

Haptics require compatible Force Touch hardware. Island’s local gestures do not require Accessibility or Input Monitoring permission; only the optional system HUD does.

## System HUD

Island can replace the stock macOS volume and brightness bezel with its own overlay. It is off by default: turn it on in **Settings → Appearance → System HUD**.

Intercepting those keys needs **Accessibility** access, because consuming a key event is the only way to stop macOS drawing its own HUD. Grant it once in **System Settings → Privacy & Security → Accessibility**; Settings shows the current state and opens that pane for you. Without the grant Island leaves the keys alone and macOS keeps its HUD.

With the HUD on, Island applies the change itself instead of forwarding the key: volume and mute through Core Audio, brightness through the DisplayServices framework. Both move in the same sixteen steps macOS uses, and holding a key repeats. Keys Island cannot act on — media playback keys, or brightness on a display that reports no writable brightness — pass straight through, so no control goes dead.

Brightness covers the built-in display; external monitors keep their own hardware controls. DisplayServices is a private framework, so a later macOS release could change it. If that happens Island reports brightness as unavailable and leaves those keys to macOS.

The overlay sits under the notch, ignores the pointer entirely so it cannot block the panel, a shelf drag, or Quick Look, dismisses itself after about a second, and follows the selected accent colour.

## YouTube and YouTube Music in Firefox

Island 1.11 includes a local companion extension for `www.youtube.com` and
`music.youtube.com`. It supports title/channel, thumbnail, play/pause, seeking,
previous/next when the website provides those controls, and clicking the artwork
to activate the exact browser tab. Live streams without a finite duration cannot
be scrubbed. Favourites and shuffle/repeat are not supported; use YouTube itself for those features.
The beat-reactive visualizer captures Firefox app audio, including sound from other
Firefox tabs (and private tabs if audible), while the selected browser media is playing.
It excludes other apps and the microphone. Audio is analyzed in memory and never saved.
Firefox audio-process changes are detected automatically; Settings → Now Playing → Retry
can restart capture after a macOS audio permission change.

1. Build and install Island as above, then run `./scripts/install-firefox.sh`.
2. In Firefox open `about:debugging#/runtime/this-firefox`.
3. Choose **Load Temporary Add-on…** and select `Browser/Firefox/manifest.json`.
4. Reload an existing YouTube/YouTube Music tab, then play a video.
5. For visualization, enable **Settings → Now Playing → Beat-reactive audio**, select Bars, Wave, or Dots, and allow macOS audio recording if asked. If it stays still, click **Retry**; Reduce Motion also disables capture.

The installer defaults to `~/Applications/Island.app`. If you installed elsewhere,
pass its path: `./scripts/install-firefox.sh /path/to/Island.app`. The native helper
is bundled with Island, so no separate Python or Node runtime is needed to use it.

Automatic player selection prefers a playing browser tab. Choose **Firefox** in
Island’s preferred-player setting to keep paused browser media selected while
Music or Spotify is also running. With multiple tabs, the most recently started
playing tab wins. Closed/disconnected tabs expire within a few seconds.

The extension only runs on the two YouTube hosts above and excludes private
windows. Its `nativeMessaging` permission connects to the bundled local helper;
there is no localhost server. Playback metadata and short-lived commands pass
through a user-private directory in `~/Library/Caches/local.island.desktop/Firefox`.
The helper removes its files when Firefox disconnects normally. Crash leftovers
are ignored once stale. The extension reads no cookies, browsing history, microphone, or audio samples.
Island itself analyzes Firefox output audio locally for the visualizer when enabled. The app fetches the thumbnail described above.

**Temporary add-ons are removed when Firefox restarts.** Repeat step 3 after a
restart. A permanent standard-Firefox installation requires Mozilla signing;
this development build is unsigned. See [Mozilla’s temporary installation guide](https://extensionworkshop.com/documentation/develop/temporary-installation-in-firefox/).

To disconnect, remove the add-on in Firefox and delete
`~/Library/Application Support/Mozilla/NativeMessagingHosts/local.island.firefox.json`.

## Local data

Preferences, notes, shelf paths, and timer state are saved in the `local.island.desktop` UserDefaults domain. Shelf entries refer to original files; they are not copies.

Island has no backend or analytics. When Firefox playback is displayed, Island downloads its video thumbnail from `i.ytimg.com` using the video ID. Music apps, user-invoked Shortcuts, and macOS sharing services manage their own connections. AirDrop sends only when you choose to share through the system interface.

## Development and checks

```sh
./scripts/test.sh
./scripts/test-layout.sh
./scripts/build.sh /private/tmp/island-build/Island.app

# Optional Firefox checks (Node.js and Python 3 are test-only dependencies):
node Tests/FirefoxTests.js
python3 Tests/FirefoxHostTests.py /private/tmp/island-build/Island.app/Contents/MacOS/IslandBrowserHost
xcrun swiftc -module-cache-path build/ModuleCache Sources/AudioSpectrum.swift Sources/SpectrumAnalyzer.swift Tests/FirefoxAudioTests.swift -o /private/tmp/island-firefox-audio-tests -framework AppKit -framework CoreAudio -framework Accelerate
/private/tmp/island-firefox-audio-tests
```

The core tests cover timing, media metadata, favourite-state parsing, gesture thresholds, hover behavior, focus-session persistence, spectrum analysis, system-HUD key stepping, and shelf selection. Native layout checks exercise real NSPanel resizing, compact/preview/full transitions, preference persistence, audio-route validation, activity-card dismissal, and missing-file handling. Native checks require a logged-in macOS desktop session.

Firefox checks cover tab selection, private-window exclusion from metadata, stale-track command rejection, exact-tab activation, native message framing, local command delivery, and disconnect cleanup. The audio check verifies process selection and disabled/paused silence; it does not prove live audio capture. Firefox audio-process discovery has been verified on the development Mac, but live bar movement and end-to-end browser playback still need manual verification.

Live checks have covered Apple Music metadata, artwork, seeking, favourite-state display, volume gestures, the output picker, shelf Quick Look, and opening the AirDrop picker. Cross-device AirDrop delivery, Spotify-specific controls, favourite mutations, and file dragging still need broader real-world testing. Physical haptic feedback must be assessed on the actual trackpad.

```text
Sources/       SwiftUI views, AppKit panels, state, and system integrations
Browser/       Firefox extension and bundled native messaging helper
Tests/         Core, native layout, and Firefox integration checks
Assets/        App icon, source artwork, and generation prompt
scripts/       Build, test, Firefox setup, and icon-generation scripts
```

Run `./scripts/build-icon.sh` to regenerate the bundled `.icns` from the source artwork. Generated builds and caches are ignored by Git.

## Current limits

This is a personal macOS utility, not full Alcove feature parity. It does not mirror other apps’ notifications, provide lock-screen widgets, or read calendars and generate meeting reminders. Global keyboard shortcuts, launch-at-login management, Spotify favourites, and Spotify album artwork are not implemented.

# Island 1.10.1

A local macOS notch companion built with SwiftUI and AppKit. Original design and implementation inspired by the idea of a Dynamic Island on Mac.

## Use

Open `/Users/xn/Applications/Island.app`. Hover over the island at the top of the display for a small preview. Click an activity, or hover over the expand button for 0.16 seconds, to open the full panel. The expand button also accepts clicks. It works on screens without a notch too.

- Tabs highlight on hover and switch after a 0.16-second dwell. The preview expand button shares this dwell and hover setting; leaving it cancels expansion. Their full 40-point-tall surface is clickable. Disable hover switching in Settings if preferred.
- **Pin** keeps the panel open. The chevron or Escape collapses it.
- **Gear** opens Settings. Settings is also available from the capsule menu bar icon and Command-comma.
- **Focus** has three named presets on the right. Edit their names and durations (1–180 minutes) in Settings → Focus & Shelf, or use the edit button above the presets. Choosing a preset resets the timer ready to start. Presets are saved independently of the default reset duration. Pause/resume, completion sounds, and completed-session count remain available. Timer state survives relaunch; elapsed time includes sleep.
- **Music** shows Music/Spotify track information with playback controls and the actual player app icon. Apple Music also shows locally supplied album artwork and album name. The idle panel matches the physical notch. During playback, two 36-point wings show artwork and the live spectrum beside it. With a running or paused focus session, the wings widen to 52 points each: music on the left and the countdown on the right, independently clickable. Settings → Appearance → Activity beside the notch can disable the wings. Screens without a notch also show compact artwork and spectrum during playback. Cover reads are cached per track with a bounded retry, and fall back to the app icon when no artwork is available. Spotify currently uses its app icon rather than remote artwork. Choose a preferred player in Settings. Automatic selection prefers Spotify when both are open. macOS may request Automation permission when detecting your music player. Browser playback is not supported.
- **Shelf** holds file shortcuts with asynchronous Quick Look thumbnails. Click to select, Command-click for multiple items, Shift-click for a range, or Command-A for all. Press Space or Preview to open native Quick Look previews, with previous/next controls for a selection; Space/Escape closes the preview. AirDrop opens the macOS sharing picker, where you choose a recipient. Remove removes the selected shortcuts. The arrow icon opens the original. Drop files on the island or browse, open, reveal in Finder, and drag files back out. Shortcuts persist unless disabled in Settings. Removing a shortcut never removes its original file. A moved original must be added again.
- **Space** includes an automatically saved quick note and a 30/60-minute Keep Awake timer. Keep Awake prevents idle display sleep, ends when Island quits, and does not override closing the lid or manually sleeping the Mac.
- **Open the player / favourites:** click the album artwork, track title, or player label to open Apple Music or Spotify. The star in the preview and full player reads and toggles the current song’s Apple Music favourite state, guarded against track changes. Spotify favourites are unavailable through this local integration; save tracks in Spotify.
- **Extended music controls** include an elapsed/remaining seek bar, ±15-second jumps, shuffle, and repeat (Apple Music: off/all/one; Spotify: off/all). Unsupported track controls are disabled or report an unavailable-control hint. Seeking is committed on release and bound to the current track, so a track change cannot seek the new song accidentally. Live radio or protected tracks may not expose a duration or allow seeking.
- **Activity cards** briefly show charging/disconnection, playback output changes, and timer completion. They appear below Island without covering its controls, dismiss after four seconds, and stay while hovered. Click a card to open the relevant panel, or dismiss with ×. Disable or preview them in Settings → General. Calendar reminders/meeting links are not included.
- **Volume** reads/writes directly through CoreAudio and follows external changes while the panel is open. Fixed-volume outputs show “Fixed”.
- **Sound output** sits beside the volume slider in every tab, and in Settings → Now Playing. Choose any connected playback device; a checkmark marks the current one. The menu stays open even with instant closing enabled. Connected/disconnected devices and changes from macOS update automatically. Each device keeps its existing volume. Switching restarts the player audio tap for the new route. Microphone and alert-sound routing are unchanged. The menu also opens macOS Sound Settings. Disconnected/stale selections are rejected with an error.

Notes, preferences, file paths, and timer state are stored locally in the `local.island.desktop` UserDefaults domain. Island has no network requests, accounts, analytics, or third-party dependencies. Launch at login is not enabled.

## Trackpad gestures and haptics

Point at the music content area, or the compact notch if enabled. Scroll vertically to adjust volume. Swipe right for the next track, left for the previous track. Settings → Gestures provides separate switches, sensitivity, and reverse-direction controls. Native scrolling direction is normalized; use the reverse options to match your preference. Momentum is ignored, direction locks per gesture, and each horizontal gesture skips at most once. Other apps, Settings, notes, the shelf, and tab controls are excluded. No Accessibility or Input Monitoring permission is needed for this local event handling.

Settings → Haptics controls native Force Touch feedback for expansion/collapse, tabs and playback/timer controls, and five-percent volume boundaries. Choose Subtle, Crisp, or Firm macOS feedback patterns, and use the test button. Supported hardware determines the physical sensation; unsupported hardware silently does nothing. There is no fake click sound.

## Settings

Island has three display sizes: compact at rest, a 360-point-wide hover preview with playback controls, a mini volume slider, and an audio output icon, and a 480-point-wide full panel. The preview body is 116 points tall; the full body remains 240. Widths are independently adjustable in Settings → Layout (preview 320–440, full 480–600). Settings → General → Small hover preview can restore full-panel hover behavior. Leaving either open view honors the existing closing settings. Dropping files and clicking activities always open the full panel. The full-panel header can return to preview; the preview's chevron collapses completely.

The quick-control strip supports Volume, Sound output, Focus timer, Keep Awake, Quick note, and a named Apple Shortcut. Show/hide controls and move them left/right in Settings → Layout. Keep Awake toggles a 30-minute session; Focus and Notes open their panels. Apple Shortcut is off by default and requires the exact name of an existing shortcut; it runs only on an explicit click using Apple's Shortcuts URL scheme. Settings remains accessible even with every quick control hidden.

Tabs can be hidden, with at least one retained. Opening a hidden feature from an activity or quick control temporarily reveals its tab without changing saved visibility. The preview shows local time and battery beside the physical notch without adding height. Battery visibility follows Appearance settings. Focus is omitted from the preview. Music and the running/paused countdown coexist in compact view; the full Music header also keeps the countdown accessible. Keyboard menu commands: Command-I opens the full panel, Command-P opens preview, and Command-Shift-P pins/unpins.

Settings uses a sidebar with General, Appearance, Layout, Now Playing, Gestures, Haptics, and Focus & Shelf. Controls are grouped in cards with a notch preview and descriptions.

Settings → Now Playing offers Bars, Wave, Dots, or Off for a real audio spectrum visualizer. A private, unmuted Core Audio tap includes only the selected music player. A 2048-sample Hann-windowed FFT measures 11 logarithmic bands, with fast attack and a short release. No generated motion is used. Silence and denied access remain still. Capture stops when playback pauses, beat reaction is disabled, the style is Off, or Reduce Motion is enabled. Compact playback indicators also use these measured levels.

macOS audio-recording permission is required. Allow Island when macOS asks; Settings → Now Playing shows the capture status and a Retry button. Audio samples stay in memory and are never written to files or uploaded. The microphone and other apps are not captured. Protected playback can withhold audio; the UI then stays still instead of faking a signal. The tap does not mute the music or change the default output. See [Apple’s audio tap documentation](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps).

Settings → General → Instant closing is enabled by default. It skips both the exit delay and resize animation while retaining the opening animation. Pinning, dragging, editing, and active controls still hold the panel open. Disable it to use the adjustable closing delay (0–2 seconds) and normal animation duration.

Open on hover or click only; optional hover-to-switch tabs; opening/closing delays; animation duration; reduced motion; four accent colors; display selection; battery visibility; default timer duration; completion sound; persistent shelf; preferred music player. System Reduce Motion is respected.

## Stability changes

Version 1.5 removes the extra 104 points of resting width and uses the display's actual notch gap. Displays without a notch use a 192-point resting panel. Hover, drop and music gestures still work over the resting area. A custom mint floating-island icon is bundled at native macOS resolutions and appears in Finder and Settings. Source artwork and its generation prompt are in `Assets`; run `./scripts/build-icon.sh` to regenerate `Assets/Island.icns`.

Version 1.3 reduces the expanded body height from 322 to 240 points, removes the initial hover wait, and uses a 0.12-second default resize with immediately available controls. Set animation duration to zero for an instant resize. Tabs have full rectangular hit targets, hover highlighting and dwell selection. Media change notifications request a refresh immediately; a two-second poll is the fallback. Music artwork availability still depends on Music. Playback clicks received during a metadata read are queued instead of discarded.

Version 1.1.1 fixes the oversized empty panel after collapse: the SwiftUI host no longer imposes the hidden expanded content as a minimum window size, and rendering is clipped to the current window bounds. A native layout regression test checks actual window dimensions through eight animated open/close cycles, state updates, instant transitions, and geometry changes. Hover tests cover immediate highlighting, dwell selection, exit cancellation, and disabling hover selection.

Pointer intent is measured independently of SwiftUI view layout. The window has eased native resizing, fixed interior layout, an edge margin, and an animation grace period. Explicit collapse suppresses reopening until the pointer leaves. Pinning, dragging, file selection, and note editing hold the panel open. Inactive tabs do not contain focusable controls. Standard text editing shortcuts are supplied by an Edit menu.

Volume changes no longer spawn shell processes. Media detection begins at launch and continues while collapsed, keeping track/artwork information current for the compact view. It uses Music/Spotify distributed notifications plus a polling fallback and a serial worker with timeouts, and stops retrying after a permission failure until Retry is selected. File icons are cached. Duplicate launches reuse the existing process.

## Build and test

Requires Xcode/Swift. Built and checked on the local arm64 Mac. The build uses the installed SDK/deployment target; compatibility with earlier macOS releases is not verified.

```sh
./scripts/build.sh
./scripts/test.sh
./scripts/test-layout.sh
```

An optional absolute output path is supported:

```sh
./scripts/build.sh /private/tmp/island-build/Island.app
```

Quit Island before replacing the installed app. The build is ad-hoc signed for local use, not notarized for public distribution. Synced Documents folders can add Finder metadata that breaks strict signature verification; the installed copy in Applications was cleaned, signed, and verified separately.

Tests cover hover intent, re-entry cancellation, interaction holds, explicit-collapse suppression, click-only mode, and timer pause/resume, persistence, completion and sleep behavior. Manual checks cover app launch/layout, settings, pinning, note persistence/editing shortcuts, adding/removing saved folder shortcuts, and creating/releasing the Keep Awake assertion. Live Apple Music metadata, album artwork, and compact-view artwork were visually verified. Cross-device AirDrop delivery, Spotify-specific controls, and file dragging require further real-world testing.

This is not full Alcove feature parity: no lock-screen widgets, system HUD replacement, or other-app notification mirroring.

Version 1.4 validation: gesture thresholds, diagonal axis locking, momentum rejection, direction reversal, disabled gestures, one-skip-per-swipe, and haptic/gesture persistence passed. A real scroll event over the music artwork adjusted volume, and the opposite scroll restored it. Haptic API invocation was checked, but physical sensation must be assessed on the user’s trackpad.

Version 1.10 adds guarded playback timing/commands, transient activity cards, and native [Quick Look](https://developer.apple.com/documentation/quicklookui) shelf previews with multi-selection and [AirDrop](https://developer.apple.com/documentation/appkit/nssharingservice/name/sendviaairdrop). Regression checks cover timing bounds, missing capability metadata, range/toggle selection, stale file filtering, and one-shot timer cards.

# App volume spike

Throwaway. Answers one question: can Island turn a single app's volume down without an audio
driver? Yes.

It taps one process, mutes that app's own output (`muteBehavior = .mutedWhenTapped`), builds a
private aggregate of the tap plus the current output device, and renders the captured frames back
at a chosen gain.

```sh
xcrun swiftc -O Spikes/AppVolume/main.swift -o /private/tmp/app-volume \
  -framework AppKit -framework CoreAudio
/private/tmp/app-volume "Music" 0.35 8       # bundle substring, gain, seconds
```

Measured on this Mac, macOS 26, Music playing a 48 kHz stereo track:

```
tap: 48000 Hz, 2 ch, 32-bit
callbacks 748, frames 382976, tap peak 0.412, output peak 0.144 (expected 0.144)
gain actually applied: 0.35
```

That proves the two halves that were missing: the render callback runs continuously at the device's
rate, and the gain shown in the UI is the gain in the samples. The mute is the tap's contract, not
something the program can measure — the only way to confirm the app is not heard twice is to listen.

## Not in the spike

- More than one app at a time, and per-app gain that survives a track change.
- Boost past 100% (needs a peak limiter; clamping crackles).
- Per-app output routing, Bluetooth and AirPlay clocks — the part that turns into thousands of lines.
- Latency compensation: a tap adds a buffer of delay, so video can drift from its picture.

## Caveat found in the reference implementation

The tap reports its own peak, not the level the app would have played at unity, so a real mixer
needs a compensation factor measured from the app's device streams. Vorssaint carries one for this.
The spike does not.

// Throwaway spike: can Island turn one app's volume down without an audio driver?
//
// It opens a process tap on one app, mutes that app's own output, and plays the
// captured frames back into the current output device at a chosen gain. Then it
// prints the peak it captured and the peak it rendered, so "did the sound come
// back at the right level" is a number, not a guess.
//
// Build:  xcrun swiftc -O Spikes/AppVolume/main.swift -o /tmp/app-volume \
//           -framework AppKit -framework CoreAudio
// Run:    /tmp/app-volume "Music" 0.35 8           # bundle, gain, seconds
//         /tmp/app-volume "Music" 1 12 --sweep     # 1.0 → 0.2 → 1.0
//         /tmp/app-volume "Music" 1 11 --mute-test # silence, then full

import AppKit
import CoreAudio
import Foundation

final class Meter {
    var peakIn: Float = 0
    var peakOut: Float = 0
    var callbacks = 0
    var frames = 0
}

func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
             element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
             into value: inout T) -> Bool {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
}

func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var value: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    }
    guard status == noErr else { return nil }
    return value as String
}

func processObjects() -> [AudioObjectID] {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
    var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
    return list
}

func defaultOutput() -> (id: AudioObjectID, uid: String)? {
    var device = AudioObjectID(0)
    guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &device),
          device != 0, let uid = readString(device, kAudioDevicePropertyDeviceUID) else { return nil }
    return (device, uid)
}

func die(_ message: String) -> Never {
    FileHandle.standardError.write(("error: " + message + "\n").data(using: .utf8)!)
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else { die("usage: app-volume <bundle substring> [gain] [seconds] [--sweep|--mute-test]") }
let needle = arguments[1].lowercased()
let gain = arguments.count > 2 ? Float(arguments[2]) ?? 0.35 : 0.35
let seconds = arguments.count > 3 ? Double(arguments[3]) ?? 6 : 6

guard #available(macOS 14.4, *) else { die("needs macOS 14.4 for a muted process tap") }

// ---- pick the process -------------------------------------------------------
var target: AudioObjectID = 0
var targetName = ""
print("apps producing audio:")
for object in processObjects() {
    var pid: pid_t = 0
    var running: UInt32 = 0
    _ = read(object, kAudioProcessPropertyPID, into: &pid)
    _ = read(object, kAudioProcessPropertyIsRunningOutput, into: &running)
    let bundle = readString(object, kAudioProcessPropertyBundleID) ?? "-"
    if running != 0 {
        print("  \(bundle)  pid \(pid)")
        let matchesPID = Int(needle).map { Int(pid) == $0 } ?? false
        if target == 0, matchesPID || bundle.lowercased().contains(needle) {
            target = object
            targetName = bundle == "-" ? "pid \(pid)" : bundle
        }
    }
}
guard target != 0 else { die("no running-output process matching \"\(needle)\" — is it playing?") }
guard let output = defaultOutput() else { die("no default output device") }
print("target: \(targetName)\noutput: \(output.uid)")

// ---- tap it, and mute the app's own copy ------------------------------------
let description = CATapDescription(stereoMixdownOfProcesses: [target])
description.name = "Island App Volume Spike"
description.isPrivate = true
description.isExclusive = false
description.muteBehavior = .mutedWhenTapped

var tap = AudioObjectID(0)
guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != 0 else { die("could not create the tap") }

var tapFormat = AudioStreamBasicDescription()
guard read(tap, kAudioTapPropertyFormat, into: &tapFormat) else { die("no tap format") }
print("tap: \(Int(tapFormat.mSampleRate)) Hz, \(tapFormat.mChannelsPerFrame) ch, \(tapFormat.mBitsPerChannel)-bit")

// ---- aggregate: the tap as input, the real device as output ------------------
let aggregate: [String: Any] = [
    kAudioAggregateDeviceNameKey: "Island App Volume Spike",
    kAudioAggregateDeviceUIDKey: UUID().uuidString,
    kAudioAggregateDeviceIsPrivateKey: true,
    kAudioAggregateDeviceMainSubDeviceKey: output.uid,
    kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output.uid]],
    kAudioAggregateDeviceTapListKey: [[
        kAudioSubTapUIDKey: description.uuid.uuidString,
        kAudioSubTapDriftCompensationKey: true,
    ]],
    kAudioAggregateDeviceTapAutoStartKey: true,
]
var device = AudioObjectID(0)
guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr, device != 0 else {
    AudioHardwareDestroyProcessTap(tap)
    die("could not create the aggregate device")
}

var streamAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                               mScope: kAudioObjectPropertyScopeOutput,
                                               mElement: kAudioObjectPropertyElementMain)
var streamBytes: UInt32 = 0
let streamCount = AudioObjectGetPropertyDataSize(device, &streamAddress, 0, nil, &streamBytes) == noErr
    ? Int(streamBytes) / MemoryLayout<AudioObjectID>.size : 0
var alive: UInt32 = 0
_ = read(device, kAudioDevicePropertyDeviceIsAlive, into: &alive)
print("aggregate: \(streamCount) output stream(s), alive \(alive), muted tap \(description.muteBehavior == .mutedWhenTapped)")

let meter = Meter()
// The callback reads this every buffer, so the level can move while audio plays —
// which is the whole point of a slider.
let liveGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
liveGain.initialize(to: gain)
var ioProc: AudioDeviceIOProcID?
let status = AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, nil) { _, input, _, output, _ in
    let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    let outputs = UnsafeMutableAudioBufferListPointer(output)
    meter.callbacks += 1
    let g = liveGain.pointee
    // The tap is usually planar stereo (one buffer per channel) while the device
    // is interleaved (one buffer holding both). Address channels by their global
    // index, so a stereo track stays stereo instead of collapsing to one side.
    let planarInput = inputs.count > 1
    let planarOutput = outputs.count > 1
    for (bufferIndex, out) in outputs.enumerated() {
        guard let outData = out.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let outChannels = Int(out.mNumberChannels)
        let outFrames = Int(out.mDataByteSize) / MemoryLayout<Float>.size / max(1, outChannels)
        for channel in 0..<outChannels {
            let global = planarOutput ? bufferIndex : channel
            let source = planarInput ? inputs[min(global, inputs.count - 1)] : inputs.first
            guard let source, let inData = source.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let inChannels = Int(source.mNumberChannels)
            let inFrames = Int(source.mDataByteSize) / MemoryLayout<Float>.size / max(1, inChannels)
            let frames = min(outFrames, inFrames)
            let offset = inChannels > 1 ? min(global, inChannels - 1) : 0
            for frame in 0..<frames {
                let original = inData[frame * inChannels + offset]
                if abs(original) > meter.peakIn { meter.peakIn = abs(original) }
                let value = original * g
                outData[frame * outChannels + channel] = value
                if abs(value) > meter.peakOut { meter.peakOut = abs(value) }
            }
            // Anything the tap did not cover stays silent rather than repeating.
            if frames < outFrames {
                for frame in frames..<outFrames { outData[frame * outChannels + channel] = 0 }
            }
            if bufferIndex == 0 && channel == 0 { meter.frames += frames }
        }
    }
}
guard status == noErr, let ioProc else {
    AudioHardwareDestroyAggregateDevice(device)
    AudioHardwareDestroyProcessTap(tap)
    die("could not install the render callback (\(status))")
}

let started = Date()
guard AudioDeviceStart(device, ioProc) == noErr else {
    AudioDeviceDestroyIOProcID(device, ioProc)
    AudioHardwareDestroyAggregateDevice(device)
    AudioHardwareDestroyProcessTap(tap)
    die("could not start the aggregate")
}

if let spec = arguments.first(where: { $0.hasPrefix("--levels=") }) {
    let steps = spec.dropFirst("--levels=".count).split(separator: ",").compactMap { item -> (Double, Double)? in
        let parts = item.split(separator: ":")
        guard parts.count == 2, let level = Double(parts[0]), let hold = Double(parts[1]) else { return nil }
        return (level, hold)
    }
    for (level, hold) in steps {
        liveGain.pointee = Float(level)
        print(String(format: "  gain -> %.1f at %.1fs (hold %.1fs)", level, Date().timeIntervalSince(started), hold))
        Thread.sleep(forTimeInterval: hold)
    }
} else if arguments.contains("--mute-test") {
    for (level, hold) in [(0.0, 6.0), (1.0, 5.0)] {
        liveGain.pointee = Float(level)
        print(String(format: "  gain -> %.0f at %.1fs (hold %.0fs)", level, Date().timeIntervalSince(started), hold))
        Thread.sleep(forTimeInterval: hold)
    }
} else if arguments.contains("--sweep") {
    for (level, hold) in [(1.0, 4.0), (0.2, 4.0), (1.0, 4.0)] {
        liveGain.pointee = Float(level)
        print(String(format: "  gain -> %.1f at %.1fs", level, Date().timeIntervalSince(started)))
        Thread.sleep(forTimeInterval: hold)
    }
} else {
    print("playing \(seconds)s at gain \(gain)… your ears are the judge of double audio")
    Thread.sleep(forTimeInterval: seconds)
}

AudioDeviceStop(device, ioProc)
AudioDeviceDestroyIOProcID(device, ioProc)
AudioHardwareDestroyAggregateDevice(device)
AudioHardwareDestroyProcessTap(tap)

print(String(format: "callbacks %d, frames %d, tap peak %.3f, output peak %.3f",
             meter.callbacks, meter.frames, meter.peakIn, meter.peakOut))
if meter.callbacks == 0 { die("no render callback ever ran") }
if meter.peakIn <= 0.0001 { die("the tap captured silence — is \(needle) actually playing?") }
let ratio = meter.peakIn > 0 ? meter.peakOut / meter.peakIn : 0
print(String(format: "peak ratio (output / tap): %.2f — a sweep reports its loudest setting", ratio))

// Throwaway spike: can Island turn one app's volume down without an audio driver?
//
// It opens a process tap on one app, mutes that app's own output, and plays the
// captured frames back into the current output device at a chosen gain. Then it
// prints the peak it captured and the peak it rendered, so "did the sound come
// back at the right level" is a number, not a guess.
//
// Build:  xcrun swiftc -O Spikes/AppVolume/main.swift -o /tmp/app-volume \
//           -framework AppKit -framework CoreAudio
// Run:    /tmp/app-volume "Music" 0.35 8
//         (bundle substring, gain 0...1, seconds)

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
guard arguments.count >= 2 else { die("usage: app-volume <bundle substring> [gain] [seconds]") }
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
        if target == 0, bundle.lowercased().contains(needle) {
            target = object
            targetName = bundle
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

let meter = Meter()
var ioProc: AudioDeviceIOProcID?
let status = AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, nil) { _, input, _, output, _ in
    let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    let outputs = UnsafeMutableAudioBufferListPointer(output)
    meter.callbacks += 1
    var rendered = false
    for (index, out) in outputs.enumerated() {
        guard let outData = out.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let outFrames = Int(out.mDataByteSize) / MemoryLayout<Float>.size / max(1, Int(out.mNumberChannels))
        if index < inputs.count, let inData = inputs[index].mData?.assumingMemoryBound(to: Float.self) {
            let inFrames = Int(inputs[index].mDataByteSize) / MemoryLayout<Float>.size / max(1, Int(inputs[index].mNumberChannels))
            let frames = min(outFrames, inFrames)
            let samples = frames * Int(min(out.mNumberChannels, inputs[index].mNumberChannels))
            for sample in 0..<samples {
                let value = inData[sample] * gain
                outData[sample] = value
                let magnitude = abs(value)
                if magnitude > meter.peakOut { meter.peakOut = magnitude }
                let source = abs(inData[sample])
                if source > meter.peakIn { meter.peakIn = source }
            }
            // Anything the tap did not cover stays silent rather than repeating.
            if samples < outFrames * Int(out.mNumberChannels) {
                for sample in samples..<(outFrames * Int(out.mNumberChannels)) { outData[sample] = 0 }
            }
            if frames > 0 { meter.frames += frames; rendered = true }
        } else {
            for sample in 0..<(outFrames * Int(out.mNumberChannels)) { outData[sample] = 0 }
        }
    }
    _ = rendered
}
guard status == noErr, let ioProc else {
    AudioHardwareDestroyAggregateDevice(device)
    AudioHardwareDestroyProcessTap(tap)
    die("could not install the render callback (\(status))")
}

guard AudioDeviceStart(device, ioProc) == noErr else {
    AudioDeviceDestroyIOProcID(device, ioProc)
    AudioHardwareDestroyAggregateDevice(device)
    AudioHardwareDestroyProcessTap(tap)
    die("could not start the aggregate")
}

print("playing \(seconds)s at gain \(gain)… your ears are the judge of double audio")
Thread.sleep(forTimeInterval: seconds)

AudioDeviceStop(device, ioProc)
AudioDeviceDestroyIOProcID(device, ioProc)
AudioHardwareDestroyAggregateDevice(device)
AudioHardwareDestroyProcessTap(tap)

print(String(format: "callbacks %d, frames %d, tap peak %.3f, output peak %.3f (expected %.3f)",
             meter.callbacks, meter.frames, meter.peakIn, meter.peakOut, meter.peakIn * gain))
if meter.callbacks == 0 { die("no render callback ever ran") }
if meter.peakIn <= 0.0001 { die("the tap captured silence — is \(needle) actually playing?") }
let ratio = meter.peakIn > 0 ? meter.peakOut / meter.peakIn : 0
print(String(format: "gain actually applied: %.2f", ratio))

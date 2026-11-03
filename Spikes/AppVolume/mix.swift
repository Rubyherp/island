// Throwaway spike 2: can two apps share one output, each at its own gain?
//
// Two process taps go into a single private aggregate. Each phase renders one
// tap at unity and the other at zero, then both, and the program measures the
// result with a Goertzel filter instead of asking anyone to listen.
//
// Build: xcrun swiftc -O Spikes/AppVolume/mix.swift -o /tmp/app-mix \
//          -framework AppKit -framework CoreAudio
// Run:   /tmp/app-mix <pidA> <pidB>

import AppKit
import CoreAudio
import Foundation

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
    guard withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }) == noErr else { return nil }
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

func defaultOutputUID() -> String? {
    var device = AudioObjectID(0)
    guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &device),
          device != 0 else { return nil }
    return readString(device, kAudioDevicePropertyDeviceUID)
}

func object(forPID pid: Int) -> AudioObjectID? {
    processObjects().first { object in
        var value: pid_t = 0
        _ = read(object, kAudioProcessPropertyPID, into: &value)
        return Int(value) == pid
    }
}

func die(_ message: String) -> Never {
    FileHandle.standardError.write(("error: " + message + "\n").data(using: .utf8)!)
    exit(1)
}

// Goertzel: magnitude of one frequency, which is all a tone test needs.
func magnitude(_ samples: UnsafePointer<Float>, count: Int, frequency: Double, sampleRate: Double) -> Double {
    guard count > 0 else { return 0 }
    let k = (0.5 + Double(count) * frequency / sampleRate).rounded()
    let omega = 2 * Double.pi * k / Double(count)
    let coefficient = 2 * cos(omega)
    var s1 = 0.0, s2 = 0.0
    for index in 0..<count {
        let s0 = Double(samples[index]) + coefficient * s1 - s2
        s2 = s1
        s1 = s0
    }
    return sqrt(max(0, s1 * s1 + s2 * s2 - coefficient * s1 * s2)) / Double(count)
}

let arguments = CommandLine.arguments
guard arguments.count >= 3, let pidA = Int(arguments[1]), let pidB = Int(arguments[2]) else {
    die("usage: app-mix <pidA> <pidB>")
}
guard #available(macOS 14.4, *) else { die("needs macOS 14.4") }
guard let outputUID = defaultOutputUID() else { die("no default output") }
guard let objectA = object(forPID: pidA), let objectB = object(forPID: pidB) else { die("a pid is not producing audio") }
print("taps: pid \(pidA) (440 Hz) and pid \(pidB) (660 Hz) -> \(outputUID)")

var taps: [AudioObjectID] = []
var uuids: [String] = []
for (index, object) in [objectA, objectB].enumerated() {
    let description = CATapDescription(stereoMixdownOfProcesses: [object])
    description.name = "Island Mix Spike \(index)"
    description.isPrivate = true
    description.isExclusive = false
    description.muteBehavior = .mutedWhenTapped
    var tap = AudioObjectID(0)
    guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != 0 else { die("tap \(index) failed") }
    taps.append(tap)
    uuids.append(description.uuid.uuidString)
}

let aggregate: [String: Any] = [
    kAudioAggregateDeviceNameKey: "Island Mix Spike",
    kAudioAggregateDeviceUIDKey: UUID().uuidString,
    kAudioAggregateDeviceIsPrivateKey: true,
    kAudioAggregateDeviceMainSubDeviceKey: outputUID,
    kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
    kAudioAggregateDeviceTapListKey: uuids.map { [kAudioSubTapUIDKey: $0, kAudioSubTapDriftCompensationKey: true] },
    kAudioAggregateDeviceTapAutoStartKey: true,
]
var device = AudioObjectID(0)
guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr, device != 0 else {
    taps.forEach { AudioHardwareDestroyProcessTap($0) }
    die("aggregate failed")
}

// Per-tap gain, read by the render callback. Two floats, one per tap.
let gains = UnsafeMutablePointer<Float>.allocate(capacity: 2)
gains.initialize(repeating: 0, count: 2)
let capture = UnsafeMutablePointer<Float>.allocate(capacity: 96_000)
var captureLength = 0
var capturing = false
let sampleRate = 48_000.0

var ioProc: AudioDeviceIOProcID?
let status = AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, nil) { _, input, _, output, _ in
    let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    let outputs = UnsafeMutableAudioBufferListPointer(output)
    // Two taps, each planar stereo: buffers arrive as A-L, A-R, B-L, B-R.
    let channelCount = max(1, inputs.count / 2)
    let perTap = max(1, inputs.count / 2)
    for (bufferIndex, out) in outputs.enumerated() {
        guard let outData = out.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let outChannels = Int(out.mNumberChannels)
        let outFrames = Int(out.mDataByteSize) / MemoryLayout<Float>.size / max(1, outChannels)
        // Both taps are summed into every output channel: this is a mix, not a patch.
        var smallest = outFrames
        for channel in 0..<outChannels {
            for frame in 0..<outFrames { outData[frame * outChannels + channel] = 0 }
            for tapIndex in 0..<2 {
                let sourceIndex = tapIndex * perTap + min(channel, perTap - 1)
                guard sourceIndex < inputs.count,
                      let inData = inputs[sourceIndex].mData?.assumingMemoryBound(to: Float.self) else { continue }
                let inChannels = Int(inputs[sourceIndex].mNumberChannels)
                let inFrames = Int(inputs[sourceIndex].mDataByteSize) / MemoryLayout<Float>.size / max(1, inChannels)
                let frames = min(outFrames, inFrames)
                let gain = gains[tapIndex]
                for frame in 0..<frames {
                    outData[frame * outChannels + channel] += inData[frame * inChannels] * gain
                }
                smallest = min(smallest, frames)
            }
        }
        if capturing, bufferIndex == 0, captureLength < 96_000 {
            // Mono sum of the interleaved output, enough for a magnitude reading.
            let frames = min(outFrames, (96_000 - captureLength) / max(1, outChannels))
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<outChannels { sum += outData[frame * outChannels + channel] }
                capture[captureLength] = sum / Float(max(1, outChannels))
                captureLength += 1
            }
        }
    }
    _ = channelCount
}
guard status == noErr, let ioProc else { die("io proc failed") }
guard AudioDeviceStart(device, ioProc) == noErr else { die("start failed") }

func measure(_ label: String, gainA: Float, gainB: Float) {
    gains[0] = gainA
    gains[1] = gainB
    Thread.sleep(forTimeInterval: 0.7)          // let the change land
    captureLength = 0
    capturing = true
    Thread.sleep(forTimeInterval: 1.0)
    capturing = false
    let a = magnitude(capture, count: captureLength, frequency: 440, sampleRate: sampleRate)
    let b = magnitude(capture, count: captureLength, frequency: 660, sampleRate: sampleRate)
    print(String(format: "  %@  gain A %.2f / B %.2f -> 440 Hz %@, 660 Hz %@", label, gainA, gainB,
                 String(format: "%.4f", a), String(format: "%.4f", b)))
    if gainA > 0 && a < 0.01 { die("\(label): the 440 Hz tone vanished") }
    if gainB > 0 && b < 0.01 { die("\(label): the 660 Hz tone vanished") }
    if gainA == 0 && a > 0.01 { die("\(label): 440 Hz leaked while its gain was zero") }
    if gainB == 0 && b > 0.01 { die("\(label): 660 Hz leaked while its gain was zero") }
}

measure("A only ", gainA: 1, gainB: 0)
measure("B only ", gainA: 0, gainB: 1)
measure("both   ", gainA: 1, gainB: 0.25)

AudioDeviceStop(device, ioProc)
AudioDeviceDestroyIOProcID(device, ioProc)
AudioHardwareDestroyAggregateDevice(device)
taps.forEach { AudioHardwareDestroyProcessTap($0) }
print("PASS: two taps, one output, independent gains")

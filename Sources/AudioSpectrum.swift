import AppKit
import CoreAudio
import Combine

/// Private, unmuted, player-only audio tap. No microphone, files or network access.
final class AudioSpectrum: ObservableObject {
    @Published private(set) var levels = [Float](repeating: 0, count: 11)
    @Published private(set) var status = "Play music to start"
    @Published private(set) var receivingAudio = false
    private let lifecycle = DispatchQueue(label: "local.island.audio.lifecycle")
    private let samples = DispatchQueue(label: "local.island.audio.samples", qos: .userInteractive)
    private var tap: AudioObjectID = 0
    private var device: AudioObjectID = 0
    private var io: AudioDeviceIOProcID?
    private var target = ""
    private var generation = 0
    private var lastSignal = Date.distantPast
    private var lastUpdate = Date.distantPast
    private var watchdog: Timer?

    func update(player: String, playing: Bool, enabled: Bool) {
        let bundle = player == "Music" ? "com.apple.Music" : (player == "Spotify" ? "com.spotify.client" : "")
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.processIdentifier ?? 0
        let next = enabled && playing && pid > 0 ? "\(bundle):\(pid)" : ""
        guard next != target else { return }
        target = next; generation += 1
        let revision = generation
        levels = Array(repeating: 0, count: 11); receivingAudio = false
        watchdog?.invalidate(); watchdog = nil
        status = !enabled ? "Beat reaction is off" : (next.isEmpty ? "Play music to start" : "Requesting player audio…")
        if !next.isEmpty {
            lastSignal = .distantPast; lastUpdate = Date()
            watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self else { return }
                if Date().timeIntervalSince(self.lastUpdate) > 2 {
                    self.levels = Array(repeating: 0, count: 11); self.receivingAudio = false
                }
                if Date().timeIntervalSince(self.lastSignal) > 3, self.status == "Live player audio" {
                    self.receivingAudio = false; self.status = "Waiting for audible player audio"
                }
            }
        }
        lifecycle.async { [weak self] in
            guard let self else { return }
            self.tearDown()
            guard !next.isEmpty else { return }
            do { try self.start(bundle: bundle, pid: pid, revision: revision) }
            catch {
                self.tearDown()
                self.publish(revision) { $0.status = "Audio access unavailable. Allow Island in System Settings, then Retry." }
            }
        }
    }
    func retry() { target = "" }
    func stop() {
        target = ""; generation += 1; watchdog?.invalidate(); watchdog = nil
        levels = Array(repeating: 0, count: 11); receivingAudio = false
        lifecycle.async { [self] in tearDown() }
    }
    private func publish(_ revision: Int, _ action: @escaping (AudioSpectrum) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == revision else { return }
            action(self)
        }
    }
    private func check(_ code: OSStatus) throws {
        if code != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
    }
    private func start(bundle: String, pid: pid_t, revision: Int) throws {
        guard #available(macOS 14.2, *) else { throw NSError(domain: "Island.Audio", code: 1) }
        let description: CATapDescription
        if #available(macOS 26.0, *) {
            description = CATapDescription(stereoMixdownOfProcesses: [])
            description.bundleIDs = [bundle]
        } else {
            var process = AudioObjectID(0), processPID = pid
            var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &processPID, &size, &process))
            guard process != 0 else { throw NSError(domain: "Island.Audio", code: 2) }
            description = CATapDescription(stereoMixdownOfProcesses: [process])
        }
        description.name = "Island Music Visualizer"
        description.isPrivate = true
        description.isExclusive = false
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap))
        var format = AudioStreamBasicDescription()
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format))
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mSampleRate > 0 else { throw NSError(domain: "Island.Audio", code: 3) }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Island Visualizer",
            kAudioAggregateDeviceUIDKey: "local.island.audio.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device))
        let analyzer = SpectrumAnalyzer()
        let sampleRate = format.mSampleRate
        // Blocks execute on a dedicated serial queue; sample buffers never escape the callback.
        try check(AudioDeviceCreateIOProcIDWithBlock(&io, device, samples) { [weak self] _, input, _, _, _ in
            guard let self else { return }
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = buffers.first, first.mNumberChannels > 0 else { return }
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / Int(first.mNumberChannels)
            guard frames > 0 else { return }
            var mono = [Float](repeating: 0, count: frames)
            var channels = 0
            for buffer in buffers {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self), buffer.mNumberChannels > 0 else { continue }
                let count = Int(buffer.mNumberChannels)
                guard Int(buffer.mDataByteSize) / MemoryLayout<Float>.size >= frames * count else { continue }
                channels += count
                for frame in 0..<frames { for channel in 0..<count { mono[frame] += data[frame * count + channel] } }
            }
            guard channels > 0 else { return }
            for index in mono.indices { mono[index] /= Float(channels) }
            guard let levels = analyzer.consume(mono, sampleRate: sampleRate) else { return }
            self.publish(revision) { state in
                state.levels = levels; state.lastUpdate = Date()
                if levels.max() ?? 0 > 0.02 {
                    state.lastSignal = Date(); state.receivingAudio = true; state.status = "Live player audio"
                }
            }
        })
        try check(AudioDeviceStart(device, io))
        publish(revision) { $0.status = "Waiting for player audio — allow audio recording if macOS asks" }
    }
    private func tearDown() {
        if device != 0 {
            if let io { AudioDeviceStop(device, io); AudioDeviceDestroyIOProcID(device, io) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != 0 { if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tap) } }
        io = nil; device = 0; tap = 0
    }
}

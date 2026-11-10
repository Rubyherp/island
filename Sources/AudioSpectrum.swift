import AppKit
import CoreAudio
import Combine
import Darwin

/// Private, unmuted, app-scoped audio tap (all Firefox tabs when selected). No microphone, files or network access.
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
    /// The clock asks for a refresh once a second while a tap is live; there is no timer of its own
    /// here, so the display going to sleep stops this along with everything else.
    private var watching = false
    private var watchingStatus = ""

    func update(player: String, playing: Bool, enabled: Bool) {
        let bundle = player == "Music" ? "com.apple.Music" : (player == "Spotify" ? "com.spotify.client" : (player == "Firefox" ? "org.mozilla.firefox" : ""))
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.processIdentifier ?? 0
        let browserProcesses = player == "Firefox" && enabled && playing ? Self.firefoxProcesses() : []
        let scope = player == "Firefox" ? "Firefox audio (all tabs)" : "player audio"
        let identity = player == "Firefox" ? browserProcesses.map(String.init).joined(separator: ",") : String(pid)
        let available = player == "Firefox" ? !browserProcesses.isEmpty : pid > 0
        let next = enabled && playing && available ? "\(bundle):\(identity)" : ""
        guard next != target else {
            if enabled && playing && player == "Firefox" && !available { status = "Waiting for Firefox’s audio process" }
            return
        }
        target = next; generation += 1
        let revision = generation
        levels = Array(repeating: 0, count: 11); receivingAudio = false
        watching = !next.isEmpty
        watchingStatus = "Live \(scope)"
        status = !enabled ? "Beat reaction is off" : (next.isEmpty ? "Play music to start" : "Requesting \(scope)…")
        if watching { lastSignal = .distantPast; lastUpdate = Date() }
        lifecycle.async { [weak self] in
            guard let self else { return }
            self.tearDown()
            guard !next.isEmpty else { return }
            do { try self.start(bundle: bundle, pid: pid, browserProcesses: browserProcesses, scope: scope, revision: revision) }
            catch {
                self.tearDown()
                self.publish(revision) { $0.status = "Audio access unavailable. Allow Island in System Settings, then Retry." }
            }
        }
    }
    func retry() { target = "" }

    /// Called by the app clock once a second. Levels nobody can see decay to zero, and a live tap
    /// that has gone quiet says so instead of leaving a frozen bar chart on screen.
    func tick() {
        guard watching else { return }
        if Date().timeIntervalSince(lastUpdate) > 2 {
            levels = Array(repeating: 0, count: 11); receivingAudio = false
        }
        if Date().timeIntervalSince(lastSignal) > 3, status == watchingStatus {
            receivingAudio = false; status = "Waiting for audible \(watchingStatus.replacingOccurrences(of: "Live ", with: ""))"
        }
    }

    func stop() {
        target = ""; generation += 1; watching = false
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
    private func start(bundle: String, pid: pid_t, browserProcesses: [AudioObjectID], scope: String, revision: Int) throws {
        guard #available(macOS 14.2, *) else { throw NSError(domain: "Island.Audio", code: 1) }
        let description: CATapDescription
        if bundle == "org.mozilla.firefox" {
            // Resolve exact executables inside the Firefox bundle. The generic Mozilla
            // helper bundle ID is shared with other apps and is too broad to capture.
            guard !browserProcesses.isEmpty else { throw NSError(domain: "Island.Audio", code: 2) }
            description = CATapDescription(stereoMixdownOfProcesses: browserProcesses)
        } else if #available(macOS 26.0, *) {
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
                    state.lastSignal = Date(); state.receivingAudio = true; state.status = "Live \(scope)"
                }
            }
        })
        try check(AudioDeviceStart(device, io))
        publish(revision) { $0.status = "Waiting for \(scope) — allow audio recording if macOS asks" }
    }
    /// Core Audio may attribute Firefox playback to its main process or a helper.
    /// Re-resolve while playing so a replaced helper rebuilds the tap automatically.
    static func firefoxProcesses() -> [AudioObjectID] {
        guard #available(macOS 14.2, *),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.mozilla.firefox") else { return [] }
        let root = app.resolvingSymlinksInPath().path + "/"
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let result = objects.withUnsafeMutableBytes { AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!) }
        guard result == noErr else { return [] }
        return objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).filter { object in
            var pid = pid_t(0)
            var bytes = UInt32(MemoryLayout<pid_t>.size)
            var property = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &property, 0, nil, &bytes, &pid) == noErr else { return false }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
            let executable = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath().path
            return executable.hasPrefix(root)
        }.sorted()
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

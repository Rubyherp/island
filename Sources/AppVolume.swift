import AppKit
import CoreAudio

/// One app making sound, with the level the user chose for it.
struct MixerApp: Identifiable, Equatable {
    /// The bundle identifier is the identity, so a relaunched app keeps its level.
    let id: String
    var name: String
    var pid: pid_t
    var icon: NSImage?
    var percent: Double
    var muted: Bool
    var isTapped: Bool
}

/// Per-app volume without an audio driver.
///
/// An app at 100% is never touched: it plays exactly as macOS would play it, so
/// "full" is by definition what you hear without Island. Lowering one creates a
/// muted process tap on that app and renders its frames back into the current
/// output at the chosen gain. Raising it back to 100% destroys the tap.
///
/// All Core Audio work happens on one serial queue; `apps` is published on main.
final class AppVolumeMixer: ObservableObject {
    @Published private(set) var apps: [MixerApp] = []
    @Published private(set) var status = ""
    /// Whether any app has a level saved. Keeps the scan going when nothing is
    /// tapped yet, so a saved level applies the moment that app starts playing.
    @Published private(set) var hasLevels = false
    @Published private(set) var soloedAppID: String? = nil

    private struct Tap {
        let object: AudioObjectID
        let uuid: String
    }

    private let queue = DispatchQueue(label: "local.island.mixer")
    private let store: UserDefaults
    private var levels = MixerLevels()
    private var lastRunning: [(id: String, pid: pid_t, name: String, icon: NSImage?)] = []
    private var taps: [String: Tap] = [:]
    private var order: [String] = []
    private var aggregate = AudioObjectID(0)
    private var ioProc: AudioDeviceIOProcID?
    private var outputUID = ""
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var gains: UnsafeMutablePointer<Float>
    private let gainCapacity = 32

    init(store: UserDefaults = .standard) {
        self.store = store
        gains = .allocate(capacity: gainCapacity)
        gains.initialize(repeating: 0, count: gainCapacity)
        // Stored as JSON data: a nested dictionary survives the preferences
        // daemon less reliably than a blob, and the blob round-trips exactly.
        levels = MixerLevels(data: store.data(forKey: "appVolumes"))
        hasLevels = !levels.isEmpty
        queue.async { [weak self] in self?.scan() }
    }

    deinit {
        stopEngine()
        gains.deallocate()
    }

    // MARK: - Public

    func refresh() {
        queue.async { [weak self] in self?.scan() }
    }

    /// Moves one row by `delta` percentage points. The wheel uses this so a
    /// scroll over a channel strip trims that channel, never the master volume.
    func adjust(by delta: Double, for bundleID: String) {
        guard delta.isFinite, delta != 0 else { return }
        let current = apps.first { $0.id == bundleID }?.percent ?? levels.level(for: bundleID)
        setLevel(current + delta, for: bundleID)
    }

    func setLevel(_ percent: Double, for bundleID: String) {
        queue.async { [weak self] in
            guard let self else { return }
            let wasTapped = MixerVolume.wantsTap(percent: self.levels.level(for: bundleID))
            let clamped = min(100, max(0, percent.isFinite ? percent : 100))
            guard self.levels.set(clamped, for: bundleID) else { return }
            self.persist()
            if wasTapped != MixerVolume.wantsTap(percent: clamped) {
                self.scan()
            } else if let index = self.order.firstIndex(of: bundleID), index < self.gainCapacity {
                self.gains[index] = Float(MixerVolume.amplitude(percent: clamped))
                self.publish()
            } else {
                self.publish()
            }
        }
    }

    func toggleMute(for bundleID: String) {
        queue.async { [weak self] in
            guard let self else { return }
            let wasTapped = MixerVolume.wantsTap(percent: self.levels.level(for: bundleID))
            let next = self.levels.toggleMute(for: bundleID)
            self.persist()
            if wasTapped != MixerVolume.wantsTap(percent: next) {
                self.scan()
            } else if let index = self.order.firstIndex(of: bundleID), index < self.gainCapacity {
                self.gains[index] = Float(MixerVolume.amplitude(percent: next))
                self.publish()
            } else {
                self.publish()
            }
        }
    }

    func toggleSolo(for bundleID: String) {
        queue.async { [weak self] in
            guard let self else { return }
            let activeIDs = self.lastRunning.map(\.id)
            self.levels.toggleSolo(for: bundleID, activeIDs: activeIDs)
            self.persist()
            self.scan()
        }
    }

    func resetAll() {
        queue.async { [weak self] in
            guard let self else { return }
            self.levels.resetAll()
            self.persist()
            self.scan()
        }
    }

    func activateApp(_ app: MixerApp) {
        if let running = NSRunningApplication(processIdentifier: app.pid) {
            running.activate(options: [])
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: - Scanning

    private func scan() {
        guard #available(macOS 14.4, *) else {
            return publishStatus("Per-app volume needs macOS 14.4 or later")
        }
        lastRunning = Self.appsProducingAudio(excluding: getpid())
        let wanted = lastRunning.filter { MixerVolume.wantsTap(percent: levels.level(for: $0.id)) }
        if MixerPlan.shouldRebuild(wanted: wanted.map(\.id), tapped: order, aggregatePresent: aggregate != 0) {
            rebuild(wanted)
        } else {
            for (index, bundleID) in order.enumerated() where index < gainCapacity {
                gains[index] = Float(MixerVolume.amplitude(percent: levels.level(for: bundleID)))
            }
        }
        publish()
    }

    private func publish() {
        let live = Set(order)
        let rows = lastRunning
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { app -> MixerApp in
            let percent = levels.level(for: app.id)
            return MixerApp(id: app.id, name: app.name, pid: app.pid, icon: app.icon,
                            percent: percent, muted: percent < 0.5,
                            isTapped: live.contains(app.id))
        }
        let empty = rows.isEmpty
        let hasLevels = !levels.isEmpty
        let soloID = levels.soloedID
        DispatchQueue.main.async { [weak self] in
            self?.apps = rows
            self?.status = empty ? "No app is playing sound" : ""
            self?.hasLevels = hasLevels
            self?.soloedAppID = soloID
        }
    }

    private func persist() {
        guard let data = levels.encode() else { return }
        store.set(data, forKey: "appVolumes")
    }

    // MARK: - Engine

    private func rebuild(_ wanted: [(id: String, pid: pid_t, name: String, icon: NSImage?)]) {
        guard #available(macOS 14.4, *) else { return }
        stopEngine()
        guard !wanted.isEmpty else { return }
        guard let uid = Self.defaultOutputUID() else { return publishStatus("No sound output") }

        var created: [String: Tap] = [:]
        for app in wanted {
            guard let tap = Self.makeTap(pid: app.pid) else { continue }
            created[app.id] = tap
        }
        guard let device = Self.makeAggregate(taps: Array(created.values), outputUID: uid) else {
            created.values.forEach { AudioHardwareDestroyProcessTap($0.object) }
            return publishStatus("Could not open the mix output")
        }

        outputUID = uid
        taps = created
        order = wanted.map(\.id).filter { created[$0] != nil }
        aggregate = device
        for (index, bundleID) in order.enumerated() where index < gainCapacity {
            gains[index] = Float(MixerVolume.amplitude(percent: levels.level(for: bundleID)))
        }
        startEngine(on: device)
        publishStatus("")
        observeDeviceChanges()
    }

    private func startEngine(on device: AudioObjectID) {
        var proc: AudioDeviceIOProcID?
        let gains = self.gains
        let tapCount = order.count
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, input, _, output, _ in
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputs = UnsafeMutableAudioBufferListPointer(output)
            guard tapCount > 0, inputs.count >= tapCount else { return }
            // Each tap arrives as one buffer per channel; the output follows the device layout.
            let perTap = max(1, inputs.count / tapCount)
            for out in outputs {
                guard let outData = out.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let outChannels = Int(out.mNumberChannels)
                let outFrames = Int(out.mDataByteSize) / MemoryLayout<Float>.size / max(1, outChannels)
                for channel in 0..<outChannels {
                    for frame in 0..<outFrames { outData[frame * outChannels + channel] = 0 }
                    for tap in 0..<tapCount {
                        let source = tap * perTap + min(channel, perTap - 1)
                        guard source < inputs.count,
                              let inData = inputs[source].mData?.assumingMemoryBound(to: Float.self) else { continue }
                        let inChannels = Int(inputs[source].mNumberChannels)
                        let inFrames = Int(inputs[source].mDataByteSize) / MemoryLayout<Float>.size / max(1, inChannels)
                        let frames = min(outFrames, inFrames)
                        let gain = gains[tap]
                        for frame in 0..<frames {
                            outData[frame * outChannels + channel] += inData[frame * inChannels] * gain
                        }
                    }
                }
            }
        }
        guard status == noErr, let proc, AudioDeviceStart(device, proc) == noErr else {
            if let proc { AudioDeviceDestroyIOProcID(device, proc) }
            return publishStatus("Could not start the mix")
        }
        ioProc = proc
    }

    private func stopEngine() {
        guard #available(macOS 14.4, *) else { return }
        if aggregate != 0, let ioProc {
            AudioDeviceStop(aggregate, ioProc)
            AudioDeviceDestroyIOProcID(aggregate, ioProc)
        }
        ioProc = nil
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate) }
        aggregate = 0
        taps.values.forEach { AudioHardwareDestroyProcessTap($0.object) }
        taps = [:]
        order = []
        removeDeviceListener()
    }

    private func publishStatus(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.status = text }
    }

    // MARK: - Core Audio plumbing

    private func observeDeviceChanges() {
        guard deviceListener == nil else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.queue.async {
                guard let uid = Self.defaultOutputUID(), uid != self.outputUID else { return }
                self.scan()
            }
        }
        deviceListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
    }

    private func removeDeviceListener() {
        guard let deviceListener else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, deviceListener)
        self.deviceListener = nil
    }

    private static func appsProducingAudio(excluding ownPID: pid_t) -> [(id: String, pid: pid_t, name: String, icon: NSImage?)] {
        guard #available(macOS 14.4, *) else { return [] }
        return processObjects().compactMap { object in
            var pid: pid_t = 0
            var running: UInt32 = 0
            _ = read(object, kAudioProcessPropertyPID, into: &pid)
            _ = read(object, kAudioProcessPropertyIsRunningOutput, into: &running)
            guard running != 0, pid > 0, pid != ownPID,
                  let bundle = readString(object, kAudioProcessPropertyBundleID), !bundle.isEmpty,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy != .prohibited else { return nil }
            return (bundle, pid, app.localizedName ?? bundle, app.icon)
        }
    }

    private static func makeTap(pid: pid_t) -> Tap? {
        guard #available(macOS 14.4, *), let object = processObject(forPID: pid) else { return nil }
        let description = CATapDescription(stereoMixdownOfProcesses: [object])
        description.name = "Island Mixer"
        description.isPrivate = true
        description.isExclusive = false
        description.muteBehavior = .mutedWhenTapped
        var tap = AudioObjectID(0)
        let status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != 0 else { return nil }
        return Tap(object: tap, uuid: description.uuid.uuidString)
    }

    private static func makeAggregate(taps: [Tap], outputUID: String) -> AudioObjectID? {
        guard #available(macOS 14.4, *) else { return nil }
        let entries = taps.map { [kAudioSubTapUIDKey: $0.uuid, kAudioSubTapDriftCompensationKey: true] }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Island Mixer",
            kAudioAggregateDeviceUIDKey: "local.island.mixer.\\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: entries,
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        var device = AudioObjectID(0)
        guard AudioHardwareCreateAggregateDevice(description as CFDictionary, &device) == noErr else { return nil }
        return device
    }

    private static func defaultOutputUID() -> String? {
        var device = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &device),
              device != 0 else { return nil }
        return readString(device, kAudioDevicePropertyDeviceUID)
    }

    private static func processObjects() -> [AudioObjectID] {
        guard #available(macOS 14.4, *) else { return [] }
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

    private static func processObject(forPID pid: pid_t) -> AudioObjectID? {
        guard #available(macOS 14.4, *) else { return nil }
        return processObjects().first { object in
            var value: pid_t = 0
            _ = read(object, kAudioProcessPropertyPID, into: &value)
            return value == pid
        }
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                into value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutableBytes(of: &value) { buffer in
            guard let base = buffer.baseAddress else { return false }
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, base) == noErr
        }
    }

    private static func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        guard status == noErr else { return nil }
        return value as String
    }
}

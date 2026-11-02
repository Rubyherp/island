import AppKit
import CoreAudio
import Combine

struct AudioOutput: Identifiable, Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let symbol: String
    let isBluetooth: Bool
}

extension SystemAudio {
    private static func text(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
    private static func integer(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
    static func outputDevices() -> [AudioOutput] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard integer(id, kAudioDevicePropertyDeviceIsAlive) == 1,
                  integer(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioDevicePropertyScopeOutput) == 1,
                  let uid = text(id, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("local.island.audio."),
                  let name = text(id, kAudioObjectPropertyName) else { return nil }
            var stream = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &stream, 0, nil, &bytes) == noErr, bytes >= MemoryLayout<AudioBufferList>.size else { return nil }
            let storage = UnsafeMutableRawPointer.allocate(byteCount: Int(bytes), alignment: MemoryLayout<AudioBufferList>.alignment)
            defer { storage.deallocate() }
            guard AudioObjectGetPropertyData(id, &stream, 0, nil, &bytes, storage) == noErr else { return nil }
            let buffers = UnsafeMutableAudioBufferListPointer(storage.assumingMemoryBound(to: AudioBufferList.self))
            guard buffers.contains(where: { $0.mNumberChannels > 0 }) else { return nil }
            let transport = integer(id, kAudioDevicePropertyTransportType)
            let isBluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
            let symbol: String
            if name.localizedCaseInsensitiveContains("airpods") { symbol = "airpodspro" }
            else if name.localizedCaseInsensitiveContains("headphone") { symbol = "headphones" }
            else {
                switch transport {
                case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: symbol = "headphones"
                case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: symbol = "display"
                case kAudioDeviceTransportTypeAirPlay: symbol = "airplay.audio"
                case kAudioDeviceTransportTypeUSB: symbol = "hifispeaker"
                default: symbol = "speaker.wave.2"
                }
            }
            return AudioOutput(id: id, uid: uid, name: name, symbol: symbol, isBluetooth: isBluetooth)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// Set playback output only; do not alter input, alert routing, or device volumes.
    static func selectOutput(_ id: AudioObjectID) -> Bool {
        guard outputDevices().contains(where: { $0.id == id }) else { return false }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var writable = DarwinBoolean(false)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectIsPropertySettable(system, &address, &writable) == noErr, writable.boolValue else { return false }
        var value = id
        return AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value) == noErr
    }
}

final class AudioOutputs: ObservableObject {
    @Published private(set) var devices: [AudioOutput] = []
    @Published private(set) var selectedID: AudioObjectID?
    @Published private(set) var error = ""
    var onChange: (() -> Void)?
    /// The route that was selected before the current one, so a disconnect can still be recognised
    /// as a Bluetooth route after the device has left `devices`.
    private(set) var previous: AudioOutput?
    var selected: AudioOutput? { devices.first { $0.id == selectedID } }
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    init() {
        refresh()
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, callback) == noErr {
                listeners.append((address, callback))
            }
        }
    }
    func refresh() {
        let previous = selected
        let available = SystemAudio.outputDevices()
        if devices != available { devices = available }
        let current = SystemAudio.device()
        if selectedID != current { selectedID = current; self.previous = previous; error = ""; onChange?() }
    }
    @discardableResult func select(_ output: AudioOutput) -> Bool {
        guard SystemAudio.outputDevices().contains(where: { $0.id == output.id && $0.uid == output.uid }),
              SystemAudio.selectOutput(output.id) else {
            error = "Couldn’t switch to \(output.name). It may have disconnected."
            refresh(); return false
        }
        error = ""; refresh()
        return true
    }
    func stop() {
        for (var address, callback) in listeners {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, callback)
        }
        listeners.removeAll()
    }
    deinit { stop() }
}

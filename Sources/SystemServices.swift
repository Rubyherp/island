import AppKit
import ImageIO
import CoreAudio
import IOKit.pwr_mgt

/// CoreAudio avoids process launches and out-of-order volume writes while dragging.
enum SystemAudio {
    static func device() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id: AudioObjectID = 0
        var size = UInt32(MemoryLayout.size(ofValue: id))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }
    static func volumeChannels(_ id: AudioObjectID) -> [UInt32] {
        let channels: [UInt32] = [0, 1, 2]
        let supported = channels.filter { channel in
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: channel)
            var writable = DarwinBoolean(false)
            return AudioObjectHasProperty(id, &a) && AudioObjectIsPropertySettable(id, &a, &writable) == noErr && writable.boolValue
        }
        return supported.contains(0) ? [0] : supported
    }
    static func read() -> (Double, Bool)? {
        guard let id = device() else { return nil }
        let channels = volumeChannels(id)
        guard !channels.isEmpty else { return nil }
        var values: [Double] = []
        for c in channels {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: c)
            var value: Float32 = 0
            var size = UInt32(MemoryLayout.size(ofValue: value))
            if AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr { values.append(Double(value)) }
        }
        guard !values.isEmpty else { return nil }
        var mute: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: mute))
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
        _ = AudioObjectGetPropertyData(id, &a, 0, nil, &size, &mute)
        return (values.reduce(0, +) / Double(values.count) * 100, mute != 0)
    }
    static func write(_ percent: Double) {
        guard let id = device() else { return }
        for c in volumeChannels(id) {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: c)
            var value = Float32(min(100, max(0, percent)) / 100)
            _ = AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value)
        }
    }
    static func mute(_ enabled: Bool) -> Bool {
        guard let id = device() else { return false }
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
        var value: UInt32 = enabled ? 1 : 0
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value) == noErr
    }
}

final class AwakeService {
    private var assertion: IOPMAssertionID = 0
    private(set) var active = false
    func start() -> Bool {
        stop()
        active = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Island keep awake" as CFString, &assertion) == kIOReturnSuccess
        return active
    }
    func stop() { if active { IOPMAssertionRelease(assertion) }; active = false }
    deinit { stop() }
}

/// A single worker, bounded Apple event timeout, and process watchdog prevent hung polls.
final class MediaBridge {
    let queue = DispatchQueue(label: "local.island.media", qos: .utility)
    func run(_ source: String, completion: @escaping (String, Bool) -> Void) {
        queue.async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", "with timeout of 3 seconds\n\(source)\nend timeout"]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            do {
                try task.run()
                let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: timeout)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                timeout.cancel()
                let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                DispatchQueue.main.async { completion(text, task.terminationStatus == 0) }
            } catch { DispatchQueue.main.async { completion("", false) } }
        }
    }
}

extension MediaBridge {
    static func literal(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Read the current track's embedded artwork locally; never search a remote catalog.
    func musicArtwork(_ snapshot: MediaSnapshot, completion: @escaping (NSImage?) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("island-cover-\(UUID().uuidString)")
        let title = Self.literal(snapshot.title)
        let artist = Self.literal(snapshot.artist)
        let album = Self.literal(snapshot.album)
        let path = Self.literal(url.path)
        run("""
        tell application "Music"
            set currentItem to current track
            if name of currentItem is not \(title) or artist of currentItem is not \(artist) or album of currentItem is not \(album) then return "changed"
            if (count of artworks of currentItem) is 0 then return "missing"
            set coverBytes to raw data of artwork 1 of currentItem
        end tell
        set coverFile to open for access POSIX file \(path) with write permission
        try
            set eof coverFile to 0
            write coverBytes to coverFile
            close access coverFile
        on error errorMessage number errorNumber
            try
                close access coverFile
            end try
            error errorMessage number errorNumber
        end try
        return "ok"
        """) { result, success in
            defer { try? FileManager.default.removeItem(at: url) }
            guard success, result == "ok", let bytes = try? Data(contentsOf: url), bytes.count <= 20_000_000,
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else {
                completion(nil); return
            }
            completion(NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height)))
        }
    }
}

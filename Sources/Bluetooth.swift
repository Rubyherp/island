import Foundation

struct BluetoothDevice: Equatable, Identifiable {
    let id: String
    let name: String
    let minorType: String
    let battery: String?

    var detail: String { battery.map { "Connected · \($0)" } ?? "Connected" }

    var symbol: String {
        let name = name.lowercased()
        let type = minorType.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods") { return "airpodspro" }
        if name.contains("keyboard") || type.contains("keyboard") { return "keyboard" }
        if name.contains("mouse") || type.contains("mouse") { return "computermouse" }
        if name.contains("trackpad") || type.contains("trackpad") { return "trackpad" }
        if type.contains("head") { return "headphones" }
        return "dot.radiowaves.left.and.right"
    }
}

/// The system's Bluetooth JSON is the only source here: it needs no Bluetooth permission prompt
/// and exposes the connected-device names and battery levels macOS already knows.
enum BluetoothPlanner {
    enum Change: Equatable {
        case connected(BluetoothDevice)
        case disconnected(BluetoothDevice)
    }

    static func connected(fromJSON data: Data) -> [BluetoothDevice]? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let raw = root["SPBluetoothDataType"] else { return nil }
        let sections: [[String: Any]]
        if let list = raw as? [[String: Any]] {
            sections = list
        } else if let single = raw as? [String: Any] {
            sections = [single]
        } else {
            return nil
        }
        var devices: [BluetoothDevice] = []
        for section in sections {
            guard let connected = section["device_connected"] else { continue }
            if let list = connected as? [[String: Any]] {
                for entry in list { devices += parse(entry) }
            } else if let dictionary = connected as? [String: Any] {
                devices += parse(dictionary)
            }
        }
        return devices
    }

    static func changes(previous: [String: BluetoothDevice], current: [BluetoothDevice]) -> [Change] {
        var currentByID: [String: BluetoothDevice] = [:]
        for device in current { currentByID[device.id] = device }
        let connected = current.filter { previous[$0.id] == nil }
            .sorted { $0.name < $1.name }
            .map(Change.connected)
        let disconnected = previous.values.filter { currentByID[$0.id] == nil }
            .sorted { $0.name < $1.name }
            .map(Change.disconnected)
        return connected + disconnected
    }

    private static func parse(_ entry: [String: Any]) -> [BluetoothDevice] {
        var devices: [BluetoothDevice] = []
        for (name, raw) in entry {
            guard let details = raw as? [String: Any] else { continue }
            let address = details["device_address"] as? String ?? name
            let minorType = details["device_minorType"] as? String ?? ""
            devices.append(BluetoothDevice(id: address, name: name, minorType: minorType,
                                           battery: batteryLevel(details)))
        }
        return devices
    }

    private static func batteryLevel(_ details: [String: Any]) -> String? {
        if let level = details["device_batteryLevel"] as? String { return level }
        if let left = details["device_batteryLevelLeft"] as? String { return left }
        if let caseLevel = details["device_batteryLevelCase"] as? String { return caseLevel }
        return nil
    }
}

/// Polls the same system profile the Bluetooth menu uses. First read seeds the known set so
/// devices that were already connected at launch do not produce a HUD.
final class BluetoothMonitor {
    var onChange: (([BluetoothPlanner.Change]) -> Void)?
    private(set) var isRunning = false

    private let queue = DispatchQueue(label: "local.island.bluetooth", qos: .utility)
    private var known: [String: BluetoothDevice] = [:]
    private var busy = false
    private var seeded = false
    private let reader: () -> Data?

    init(reader: (() -> Data?)? = nil) {
        self.reader = reader ?? Self.read
    }

    /// Starting means "poll now, and answer the clock whenever it asks" — the 30s cadence belongs to
    /// `TickSchedule`, so there is no second timer to keep in step or to burn a wakeup while the
    /// display is asleep.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        seeded = false
        known = [:]
        poll()
    }

    /// The clock's 30-second job; a monitor that is switched off costs nothing.
    func pollIfRunning() {
        guard isRunning else { return }
        poll()
    }

    /// Called when the default audio route changes, so AirPods appear immediately instead of
    /// waiting for the next profile poll.
    func refresh() { poll() }

    func stop() { isRunning = false }

    deinit { stop() }

    private func poll() {
        guard isRunning, !busy else { return }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let data = self.reader()
            DispatchQueue.main.async {
                self.busy = false
                guard self.isRunning, let data,
                      let devices = BluetoothPlanner.connected(fromJSON: data) else { return }
                let changes = BluetoothPlanner.changes(previous: self.known, current: devices)
                var next: [String: BluetoothDevice] = [:]
                for device in devices { next[device.id] = device }
                self.known = next
                if self.seeded { self.onChange?(changes) }
                self.seeded = true
            }
        }
    }

    private static func read() -> Data? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: timeout)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            timeout.cancel()
            guard task.terminationStatus == 0 else { return nil }
            return data
        } catch {
            return nil
        }
    }
}

import Foundation
import Darwin

// Firefox owns this process. No network listener, shell execution, or browser profile access.
guard CommandLine.arguments.last == "firefox@island.local" else { exit(1) }
let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/local.island.desktop/Firefox")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
let session = UUID().uuidString
let stateURL = directory.appendingPathComponent(session + ".json")
let commands = directory.appendingPathComponent(session, isDirectory: true)
try FileManager.default.createDirectory(at: commands, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
defer { try? FileManager.default.removeItem(at: stateURL); try? FileManager.default.removeItem(at: commands) }
let input = FileHandle.standardInput, output = FileHandle.standardOutput
func exact(_ count: Int) -> Data? {
    var data = Data()
    while data.count < count {
        guard let part = try? input.read(upToCount: count - data.count), !part.isEmpty else { return nil }
        data.append(part)
    }
    return data
}
let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "island.commands"))
timer.schedule(deadline: .now(), repeating: .milliseconds(50))
timer.setEventHandler {
    let files = (try? FileManager.default.contentsOfDirectory(at: commands, includingPropertiesForKeys: nil)) ?? []
    for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
        defer { try? FileManager.default.removeItem(at: file) }
        guard let data = try? Data(contentsOf: file), data.count < 4096,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deadline = object["deadline"] as? Double, deadline > Date().timeIntervalSince1970 else { continue }
        var size = UInt32(data.count).littleEndian
        do { try output.write(contentsOf: Data(bytes: &size, count: 4)); try output.write(contentsOf: data) } catch { exit(0) }
    }
}
timer.resume()
while let header = exact(4) {
    let size = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
    guard size > 0, size <= 16384, let data = exact(Int(size)),
          var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
    object["received"] = Date().timeIntervalSince1970
    if let encoded = try? JSONSerialization.data(withJSONObject: object) { try? encoded.write(to: stateURL, options: .atomic) }
}
timer.cancel()

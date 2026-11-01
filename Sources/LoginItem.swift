import Foundation

/// Registers Island as a login item with a LaunchAgent rather than `SMAppService`, because this
/// copy lives in ~/Applications and an ad-hoc signature cannot ship a helper bundle. The agent
/// only starts the app; the entry still shows up under Login Items like any other.
enum LoginItem {
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }
    static var fileURL: URL { directory.appendingPathComponent(LoginItemSpec.fileName) }
    static var isEnabled: Bool { FileManager.default.fileExists(atPath: fileURL.path) }
    /// The binary launchd should start. Resolved so a symlinked bundle still loads.
    static var executablePath: String {
        Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? Bundle.main.bundlePath
    }

    /// Makes the agent match the preference, rewriting a stale one if the app has moved.
    /// `executable` is overridable so the path logic can be exercised from a harness.
    @discardableResult
    static func sync(enabled: Bool, executable override: String? = nil) -> Bool {
        guard enabled else {
            if isEnabled { try? FileManager.default.removeItem(at: fileURL) }
            return false
        }
        let executable = override ?? executablePath
        if let stored = storedAgent(), LoginItemSpec.matches(stored, executable: executable) { return true }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: LoginItemSpec.plist(executable: executable), format: .xml, options: 0)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func storedAgent() -> [String: Any]? {
        guard let data = try? Data(contentsOf: fileURL),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else { return nil }
        return object as? [String: Any]
    }
}

import Foundation

/// Read from the bundle `scripts/build.sh` writes, so the version cannot drift from the binary.
enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    /// The commit the binary was built from, written by `scripts/build.sh`.
    static let commit = Bundle.main.object(forInfoDictionaryKey: "IslandCommit") as? String ?? ""
    static var identity: String { BuildIdentity.line(version: version, build: build, commit: commit) }
}

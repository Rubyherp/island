import Foundation

/// Read from the bundle `scripts/build.sh` writes, so the version cannot drift from the binary.
enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

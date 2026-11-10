import Foundation

/// Deciding whether a release is worth telling someone about. Nothing here touches the network,
/// so the comparison and the JSON reading can be asserted without a request.
enum UpdateRules {
    /// A release as it matters to this app: a version to compare, notes to show, a page to open.
    struct Release: Equatable {
        var version: String
        var notes: String
        var pageURL: String
        var zipURL: String?
        var prerelease: Bool
    }

    /// Component-wise numbers, so 1.13.10 beats 1.13.9 and 1.14 beats 1.14.0.0. A leading `v`
    /// and any suffix (`-beta.2`, ` (23)`) is ignored: the tag is what GitHub hands back, the
    /// version is what the bundle holds.
    static func numbers(_ version: String) -> [Int] {
        let trimmed = version.trimmingCharacters(in: .whitespaces)
        let core = trimmed.drop(while: { !$0.isNumber }).prefix(while: { $0.isNumber || $0 == "." })
        return core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = numbers(candidate), b = numbers(current)
        for index in 0..<max(a.count, b.count) {
            let new = index < a.count ? a[index] : 0
            let old = index < b.count ? b[index] : 0
            if new != old { return new > old }
        }
        return false
    }

    /// Reads what GitHub returns for a release. A draft never exists to downloaders, and a
    /// prerelease is only offered to a build that is itself a prerelease — otherwise a beta tag
    /// would be pushed at everyone.
    static func release(from json: [String: Any], current: String = "") -> Release? {
        guard (json["draft"] as? Bool) != true else { return nil }
        guard let tag = json["tag_name"] as? String, !tag.isEmpty else { return nil }
        let prerelease = (json["prerelease"] as? Bool) ?? false
        if prerelease && !isPrerelease(current) { return nil }
        let assets = (json["assets"] as? [[String: Any]]) ?? []
        let zip = assets.first { asset in
            let name = (asset["name"] as? String)?.lowercased() ?? ""
            return name.hasSuffix(".zip")
        }?["browser_download_url"] as? String
        return Release(version: numbers(tag).map(String.init).joined(separator: "."),
                       notes: (json["body"] as? String) ?? "",
                       pageURL: (json["html_url"] as? String) ?? "",
                       zipURL: zip,
                       prerelease: prerelease)
    }

    static func isPrerelease(_ version: String) -> Bool {
        version.lowercased().contains("beta") || version.lowercased().contains("alpha")
            || version.lowercased().contains("rc")
    }

    /// The decision the app actually acts on.
    static func offers(_ release: Release, current: String) -> Bool {
        isNewer(release.version, than: current)
    }
}

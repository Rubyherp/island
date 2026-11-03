import Foundation

/// What the shelf keeps and what it lets go of. Kept free of AppKit so the
/// rules can be asserted without a drag, a window or a thumbnail.
enum ShelfRules {
    /// A key that is the same for two URLs when macOS considers them the same
    /// file. A symlink, a hardlink and a differently-capitalised path on a
    /// case-insensitive volume all resolve to one identity, which is what stops
    /// the shelf listing one document twice and deleting only one of the rows.
    ///
    /// A URL that is not on disk yet has no identity, so its standardised path
    /// stands in: two drops of the same missing file still collapse.
    static func identity(of url: URL) -> String {
        let standardized = url.standardizedFileURL
        if let identifier = try? standardized.resourceValues(forKeys: [.fileResourceIdentifierKey])
            .fileResourceIdentifier {
            return "id:\(String(describing: identifier))"
        }
        return "path:\(standardized.path)"
    }

    /// Appends the incoming URLs that the shelf does not already hold, in the
    /// order they arrived. Non-file URLs (a web link dragged in, say) are not
    /// shelvable and are dropped rather than stored as a path that cannot open.
    static func adding(_ incoming: [URL], to existing: [URL]) -> [URL] {
        var seen = Set(existing.map(identity(of:)))
        var result = existing
        for url in incoming where url.isFileURL {
            let key = identity(of: url)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(url.standardizedFileURL)
        }
        return result
    }

    /// Splits a selection into files that are still there and a count of those
    /// that are not, so the panel can warn once instead of failing per file.
    static func available(_ urls: [URL], exists: (URL) -> Bool) -> (available: [URL], missing: Int) {
        var available: [URL] = []
        var missing = 0
        for url in urls {
            if exists(url) { available.append(url) } else { missing += 1 }
        }
        return (available, missing)
    }

    /// The shelf is remembered as plain paths: a path is readable in the
    /// preferences and survives the app moving, which a bookmark blob does not.
    static func paths(for urls: [URL]) -> [String] {
        urls.map(\.path)
    }

    static func urls(from paths: [String]) -> [URL] {
        paths.map { URL(fileURLWithPath: $0) }
    }
}

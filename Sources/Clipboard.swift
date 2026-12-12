import AppKit
import CryptoKit

/// One thing that was copied: text, or an image kept as a PNG beside the history.
struct ClipboardEntry: Codable, Identifiable, Equatable {
    let id: UUID
    /// The text itself, or for an image a label like "Image 240 × 160".
    var text: String
    var date: Date
    var pinned: Bool
    /// File name in the images folder, when this entry is a picture.
    var image: String?
    /// SHA-256 of the image bytes, so the same picture copied twice is one row.
    var contentHash: String?

    init(id: UUID = UUID(), text: String, date: Date = Date(), pinned: Bool = false,
         image: String? = nil, contentHash: String? = nil) {
        self.id = id
        self.text = text
        self.date = date
        self.pinned = pinned
        self.image = image
        self.contentHash = contentHash
    }

    var isImage: Bool { image != nil }

    /// What makes two entries "the same thing": the image bytes, or the text.
    var identityKey: String { contentHash ?? text }

    /// The first line, squeezed, with a cap: a copied log file should read as one
    /// row rather than a wall of text.
    var preview: String {
        let flattened = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return flattened.count > 140 ? String(flattened.prefix(140)) + "…" : flattened
    }
}

/// The history's rules, kept free of the pasteboard and the file system.
enum ClipboardRules {
    /// How many unpinned entries are kept; pinned ones are never evicted.
    static let limit = 40
    /// Nothing longer than this is stored, so a copied disk image path or a huge
    /// blob of JSON cannot bloat the file the app rewrites on every copy.
    static let maximumLength = 64_000

    /// Trimmed text worth keeping, or nil for whitespace, empty or oversized input.
    static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > maximumLength ? String(trimmed.prefix(maximumLength)) : trimmed
    }

    /// Images larger than this are skipped rather than saved: a 40-entry history
    /// of screenshots would otherwise grow without bound.
    static let maximumImageBytes = 8 * 1024 * 1024

    /// Newest first, with an entry that is copied again moving back to the top
    /// rather than appearing twice. Copying something already pinned keeps it
    /// pinned — the pin is a decision about the text, not about that copy.
    static func inserting(_ text: String, at date: Date, into entries: [ClipboardEntry],
                          id: UUID = UUID()) -> [ClipboardEntry] {
        guard let text = normalized(text) else { return entries }
        return inserting(ClipboardEntry(id: id, text: text, date: date), into: entries)
    }

    /// Inserts any entry, text or image, keyed on what it actually is.
    static func inserting(_ entry: ClipboardEntry, into entries: [ClipboardEntry]) -> [ClipboardEntry] {
        var rest = entries
        if let index = rest.firstIndex(where: { $0.identityKey == entry.identityKey }) {
            var existing = rest.remove(at: index)
            existing.date = entry.date
            existing.text = entry.text
            rest.insert(existing, at: 0)
        } else {
            rest.insert(entry, at: 0)
        }
        return trimmed(rest)
    }

    /// Pinned entries first in the order they were pinned, then everything else
    /// newest first.
    static func ordered(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        let pinned = entries.filter(\.pinned).sorted { $0.date > $1.date }
        let recent = entries.filter { !$0.pinned }.sorted { $0.date > $1.date }
        return pinned + recent
    }

    static func togglingPin(_ id: UUID, in entries: [ClipboardEntry]) -> [ClipboardEntry] {
        entries.map { entry in
            guard entry.id == id else { return entry }
            var copy = entry
            copy.pinned.toggle()
            return copy
        }
    }

    static func removing(_ id: UUID, from entries: [ClipboardEntry]) -> [ClipboardEntry] {
        entries.filter { $0.id != id }
    }

    /// Drops the oldest unpinned entries past the limit, never a pinned one.
    static func trimmed(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        var kept: [ClipboardEntry] = []
        var unpinned = 0
        for entry in ordered(entries) {
            if entry.pinned {
                kept.append(entry)
                continue
            }
            guard unpinned < limit else { continue }
            unpinned += 1
            kept.append(entry)
        }
        return kept
    }

    static func encode(_ entries: [ClipboardEntry]) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(entries)
    }

    static func decode(_ data: Data?) -> [ClipboardEntry] {
        guard let data else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([ClipboardEntry].self, from: data) else { return [] }
        return trimmed(entries)
    }

    /// Whether a click on a clipboard row should also synthesize Command-V into
    /// the active application after copying to the pasteboard.
    static func shouldPaste(pasteOnClick: Bool, trusted: Bool, optionHeld: Bool) -> Bool {
        pasteOnClick && trusted && !optionHeld
    }

    enum Filter: String, CaseIterable, Equatable {
        case all = "All"
        case pinned = "Pinned"
        case links = "Links"
        case images = "Images"
    }

    /// Filters clipboard history by query (case- and diacritic-insensitive), optional pinned-only mode,
    /// and content-type filter while preserving pinned-first ordering.
    static func filtered(_ entries: [ClipboardEntry], query: String, pinnedOnly: Bool = false, filter: Filter = .all) -> [ClipboardEntry] {
        var base = entries
        if pinnedOnly || filter == .pinned {
            base = base.filter(\.pinned)
        } else if filter == .links {
            base = base.filter { !$0.isImage && detectedURL(in: $0.text) != nil }
        } else if filter == .images {
            base = base.filter(\.isImage)
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter {
            $0.text.localizedStandardContains(trimmed) || $0.preview.localizedStandardContains(trimmed)
        }
    }

    /// Removes all unpinned entries while preserving pinned favorites.
    static func clearingUnpinned(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        ordered(entries.filter(\.pinned))
    }

    /// Moves the highlighted entry up (`delta < 0`) or down (`delta > 0`) inside the visible list.
    static func movedSelection(current: UUID?, in entries: [ClipboardEntry], delta: Int) -> UUID? {
        guard !entries.isEmpty else { return nil }
        guard let current, let index = entries.firstIndex(where: { $0.id == current }) else {
            return delta < 0 ? entries.last?.id : entries.first?.id
        }
        let next = min(entries.count - 1, max(0, index + delta))
        return entries[next].id
    }

    /// Returns a web URL when the entry is a single http/https URL string.
    static func detectedURL(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Parses `#RGB` or `#RRGGBB` hex color strings into normalized RGB components (`0...1`) and uppercase `#RRGGBB`.
    static func detectedHexColor(in text: String) -> (r: Double, g: Double, b: Double, hex: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        let raw = String(trimmed.dropFirst())
        let expanded: String
        if raw.count == 3 {
            expanded = raw.map { "\($0)\($0)" }.joined()
        } else if raw.count == 6 {
            expanded = raw
        } else {
            return nil
        }
        guard let value = UInt32(expanded, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r: r, g: g, b: b, hex: "#" + expanded.uppercased())
    }

    private static let trackingParams: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id",
        "fbclid", "gclid", "dclid", "msclkid", "igsh", "igshid", "mc_cid", "mc_eid",
        "_hsenc", "_hsmi", "mkt_tok", "spm", "si", "ref_src", "ref_url"
    ]

    /// Detects if a text entry can be cleaned or formatted (tracking URL parameters, JSON, or messy multi-space/blank-line text).
    static func smartClean(_ text: String) -> (cleaned: String, label: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Strip tracking parameters from URLs
        if let url = detectedURL(in: trimmed),
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems, !items.isEmpty {
            let filtered = items.filter { !trackingParams.contains($0.name.lowercased()) && !$0.name.lowercased().hasPrefix("utm_") }
            if filtered.count < items.count {
                components.queryItems = filtered.isEmpty ? nil : filtered
                if let cleanedURL = components.url?.absoluteString, cleanedURL != trimmed {
                    return (cleanedURL, "Cleaned tracking URL")
                }
            }
        }

        // 2. Pretty-print minified JSON (or compact pretty JSON)
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            let isMultiLine = trimmed.contains("\n")
            let options: JSONSerialization.WritingOptions = isMultiLine
                ? [.sortedKeys, .withoutEscapingSlashes]
                : [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            if let formattedData = try? JSONSerialization.data(withJSONObject: obj, options: options),
               let formatted = String(data: formattedData, encoding: .utf8),
               formatted != trimmed {
                return (formatted, isMultiLine ? "Minified JSON" : "Formatted JSON")
            }
        }

        // 3. Collapse excessive whitespace / blank lines / non-breaking spaces
        var normalized = trimmed.replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\r\n", with: "\n")
        if let multiBlank = try? NSRegularExpression(pattern: "\n{3,}") {
            let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
            normalized = multiBlank.stringByReplacingMatches(in: normalized, range: range, withTemplate: "\n\n")
        }
        if let multiSpace = try? NSRegularExpression(pattern: "[ \t]{2,}") {
            let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
            normalized = multiSpace.stringByReplacingMatches(in: normalized, range: range, withTemplate: " ")
        }
        if normalized != trimmed {
            return (normalized, "Cleaned whitespace")
        }
        return nil
    }
}

/// Watches the pasteboard while the user has history switched on.
///
/// Reading the pasteboard needs no permission at all: `changeCount` is a public
/// counter, and the text is read only when it moves. Nothing leaves the Mac —
/// the history is a JSON file in Application Support, and it starts empty.
final class ClipboardStore: ObservableObject {
    /// Pasteboard conventions used by password managers and other apps for
    /// content that must not be retained in clipboard history.
    private static let excludedTypes: Set<NSPasteboard.PasteboardType> = [
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")
    ]

    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var recording = false
    @Published private(set) var lastError = ""

    private let pasteboard: NSPasteboard
    private let fileURL: URL
    private let imagesURL: URL
    private var lastChange = -1
    private let queue = DispatchQueue(label: "local.island.clipboard")

    init(pasteboard: NSPasteboard = .general, fileURL: URL? = nil) {
        self.pasteboard = pasteboard
        self.fileURL = fileURL ?? Self.defaultFileURL()
        // Images sit beside the history file; a folder keeps the JSON small.
        imagesURL = self.fileURL.deletingLastPathComponent()
            .appendingPathComponent("clipboard-images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
        entries = ClipboardRules.decode(try? Data(contentsOf: self.fileURL))
        lastChange = pasteboard.changeCount
    }


    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let folder = base.appendingPathComponent("local.island.desktop", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("clipboard.json")
    }

    // MARK: - Recording

    /// Recording is a state, not a timer: the app's one clock polls this at its own cadence.
    func setRecording(_ on: Bool) {
        guard on != recording else { return }
        recording = on
        if on { lastChange = pasteboard.changeCount }
    }

    /// Called by the app's clock; also usable directly, which is what the tests do.
    func capture() {
        guard recording else { return }
        let change = pasteboard.changeCount
        guard change != lastChange else { return }
        lastChange = change
        guard Self.excludedTypes.isDisjoint(with: pasteboard.types ?? []) else { return }
        if let text = pasteboard.string(forType: .string) {
            record(text)
        } else if let png = Self.pngData(from: pasteboard) {
            recordImage(png)
        }
    }

    func record(_ text: String, at date: Date = Date()) {
        let updated = ClipboardRules.inserting(text, at: date, into: entries)
        guard updated != entries else { return }
        entries = updated
        persist()
    }

    // MARK: - Acting on an entry

    func copy(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        if let image = entry.image, let data = try? Data(contentsOf: imagesURL.appendingPathComponent(image)) {
            // PNG for fidelity, TIFF because some older apps only ask for that.
            pasteboard.setData(data, forType: .png)
            if let rep = NSBitmapImageRep(data: data), let tiff = rep.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)
            }
        } else {
            pasteboard.setString(entry.text, forType: .string)
        }
        // The copy this makes is the same thing, so it is not recorded twice —
        // it just moves back to the top of the list.
        lastChange = pasteboard.changeCount
        if entry.isImage {
            var moved = entry
            moved.date = Date()
            let updated = ClipboardRules.inserting(moved, into: entries)
            if updated != entries { entries = updated; persist() }
        } else {
            record(entry.text)
        }
    }

    /// Where the entry's picture lives, for the row that draws it.
    func imageURL(for entry: ClipboardEntry) -> URL? {
        entry.image.map { imagesURL.appendingPathComponent($0) }
    }

    /// Cleans or formats a text entry in place and copies the result to the pasteboard.
    @discardableResult
    func cleanAndCopy(_ entry: ClipboardEntry) -> String? {
        guard !entry.isImage, let result = ClipboardRules.smartClean(entry.text) else { return nil }
        if let idx = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[idx].text = result.cleaned
            entries[idx].date = Date()
            entries = ClipboardRules.ordered(entries)
            persist()
        }
        pasteboard.clearContents()
        pasteboard.setString(result.cleaned, forType: .string)
        lastChange = pasteboard.changeCount
        return result.label
    }

    /// Materializes a clipboard entry (image, JSON, or text snippet) as a persistent file on disk for the Shelf.
    func exportToFile(_ entry: ClipboardEntry) -> URL? {
        let folder = fileURL.deletingLastPathComponent().appendingPathComponent("ShelfFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        if let imgURL = imageURL(for: entry), FileManager.default.fileExists(atPath: imgURL.path) {
            let ext = imgURL.pathExtension.isEmpty ? "png" : imgURL.pathExtension
            var dest = folder.appendingPathComponent("Clipboard-Image.\(ext)")
            var counter = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = folder.appendingPathComponent("Clipboard-Image-\(counter).\(ext)")
                counter += 1
            }
            if (try? FileManager.default.copyItem(at: imgURL, to: dest)) != nil {
                return dest
            }
            return imgURL
        }
        let trimmed = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let isJSON = ((trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")))
            && (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) != nil
        let ext = isJSON ? "json" : "txt"

        let words = entry.preview
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .prefix(4)
            .joined(separator: "-")
        let stem = words.isEmpty ? "Snippet" : String(words.prefix(28))
        var candidate = folder.appendingPathComponent("\(stem).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(stem)-\(counter).\(ext)")
            counter += 1
        }
        do {
            try Data(trimmed.utf8).write(to: candidate, options: .atomic)
            return candidate
        } catch {
            return nil
        }
    }

    func togglePin(_ entry: ClipboardEntry) {
        entries = ClipboardRules.togglingPin(entry.id, in: entries)
        persist()
    }

    func remove(_ entry: ClipboardEntry) {
        entries = ClipboardRules.removing(entry.id, from: entries)
        discardImages()
        persist()
    }

    func clear() {
        entries = ClipboardRules.clearingUnpinned(entries)
        discardImages()
        persist()
    }

    func clearAll() {
        entries = []
        discardImages(all: true)
        persist()
    }

    /// Records a picture: the bytes go to the images folder, the history keeps a
    /// label and a hash so the same picture copied again is one row.
    func recordImage(_ data: Data?, at date: Date = Date()) {
        guard let data, !data.isEmpty, data.count <= ClipboardRules.maximumImageBytes,
              let rep = NSBitmapImageRep(data: data) else { return }
        let png = rep.representation(using: .png, properties: [:]) ?? data
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        let file = imagesURL.appendingPathComponent(hash + ".png")
        if !FileManager.default.fileExists(atPath: file.path) {
            try? png.write(to: file, options: .atomic)
        }
        let label = "Image \(rep.pixelsWide) × \(rep.pixelsHigh)"
        let entry = ClipboardEntry(text: label, date: date, image: hash + ".png", contentHash: hash)
        let updated = ClipboardRules.inserting(entry, into: entries)
        guard updated != entries else { return }
        entries = updated
        discardImages()
        persist()
    }

    /// Deletes image files no entry refers to any more — including the ones the
    /// limit just dropped — so the folder cannot grow without bound.
    private func discardImages(all: Bool = false) {
        let keep = Set(entries.compactMap(\.image))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: imagesURL.path)) ?? []
        for file in files where all || !keep.contains(file) {
            try? FileManager.default.removeItem(at: imagesURL.appendingPathComponent(file))
        }
    }

    /// PNG bytes from the pasteboard, converting TIFF if that is all it offers.
    static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png), !png.isEmpty { return png }
        if let tiff = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff) {
            return rep.representation(using: .png, properties: [:])
        }
        return nil
    }

    // MARK: - Storage

    /// Sends Command-V to the active application when Accessibility is granted.
    static func synthesizePaste() {
        guard AXIsProcessTrusted(),
              let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func persist() {
        let entries = self.entries
        let url = fileURL
        queue.async { [weak self] in
            guard let data = ClipboardRules.encode(entries) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                DispatchQueue.main.async { self?.lastError = "Clipboard history could not be saved." }
            }
        }
    }

    /// Waits for every write already handed to the store to reach disk.
    ///
    /// `persist()` writes on a serial queue so a copy never blocks the main thread, which also
    /// means "saved" is invisible to the caller: a second store opened straight after a change can
    /// read the older file, and quitting in the same turn can drop the last copy. Anything that
    /// reopens the history — a test, or the quit path — asks for the flush instead of assuming it.
    func flushPendingWrites() { queue.sync {} }
}

import AppKit

/// One thing that was copied.
struct ClipboardEntry: Codable, Identifiable, Equatable {
    let id: UUID
    var text: String
    var date: Date
    var pinned: Bool

    init(id: UUID = UUID(), text: String, date: Date = Date(), pinned: Bool = false) {
        self.id = id
        self.text = text
        self.date = date
        self.pinned = pinned
    }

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

    /// Newest first, with an entry that is copied again moving back to the top
    /// rather than appearing twice. Copying something already pinned keeps it
    /// pinned — the pin is a decision about the text, not about that copy.
    static func inserting(_ text: String, at date: Date, into entries: [ClipboardEntry],
                          id: UUID = UUID()) -> [ClipboardEntry] {
        guard let text = normalized(text) else { return entries }
        var rest = entries
        if let index = rest.firstIndex(where: { $0.text == text }) {
            var existing = rest.remove(at: index)
            existing.date = date
            rest.insert(existing, at: 0)
        } else {
            rest.insert(ClipboardEntry(id: id, text: text, date: date), at: 0)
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
}

/// Watches the pasteboard while the user has history switched on.
///
/// Reading the pasteboard needs no permission at all: `changeCount` is a public
/// counter, and the text is read only when it moves. Nothing leaves the Mac —
/// the history is a JSON file in Application Support, and it starts empty.
final class ClipboardStore: ObservableObject {
    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var recording = false
    @Published private(set) var lastError = ""

    private let pasteboard: NSPasteboard
    private let fileURL: URL
    private var timer: Timer?
    private var lastChange = -1
    private let queue = DispatchQueue(label: "local.island.clipboard")

    init(pasteboard: NSPasteboard = .general, fileURL: URL? = nil) {
        self.pasteboard = pasteboard
        self.fileURL = fileURL ?? Self.defaultFileURL()
        entries = ClipboardRules.decode(try? Data(contentsOf: self.fileURL))
        lastChange = pasteboard.changeCount
    }

    deinit { timer?.invalidate() }

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let folder = base.appendingPathComponent("local.island.desktop", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("clipboard.json")
    }

    // MARK: - Recording

    func setRecording(_ on: Bool) {
        guard on != recording else { return }
        recording = on
        if on {
            lastChange = pasteboard.changeCount
            let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in self?.capture() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    /// Called by the timer; also usable directly, which is what the tests do.
    func capture() {
        guard recording else { return }
        let change = pasteboard.changeCount
        guard change != lastChange else { return }
        lastChange = change
        guard let text = pasteboard.string(forType: .string) else { return }
        record(text)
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
        pasteboard.setString(entry.text, forType: .string)
        // The copy this makes is the same text, so it is not recorded twice.
        lastChange = pasteboard.changeCount
        record(entry.text)
    }

    func togglePin(_ entry: ClipboardEntry) {
        entries = ClipboardRules.togglingPin(entry.id, in: entries)
        persist()
    }

    func remove(_ entry: ClipboardEntry) {
        entries = ClipboardRules.removing(entry.id, from: entries)
        persist()
    }

    func clear() {
        entries = []
        persist()
    }

    // MARK: - Storage

    private func persist() {
        let entries = self.entries
        let url = fileURL
        queue.async {
            guard let data = ClipboardRules.encode(entries) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.lastError = "Clipboard history could not be saved." }
            }
        }
    }
}

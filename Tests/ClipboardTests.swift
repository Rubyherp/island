import AppKit

/// The clipboard's rules and its storage, asserted without touching the real
/// pasteboard: a private pasteboard and a temporary file stand in.
@main
struct ClipboardTests {
    static func main() {
        normalizing()
        inserting()
        ordering()
        trimming()
        storage()
        capture()
        print("PASS: clipboard — normalising, dedupe, pins, limits, storage and capture")
    }

    static func normalizing() {
        assert(ClipboardRules.normalized("  hello \n") == "hello", "Surrounding whitespace is dropped")
        assert(ClipboardRules.normalized("a\nb") == "a\nb", "An inner line break is part of the text")
        assert(ClipboardRules.normalized("   ") == nil, "Whitespace is not worth keeping")
        assert(ClipboardRules.normalized("") == nil)
        let long = String(repeating: "x", count: ClipboardRules.maximumLength + 500)
        assert(ClipboardRules.normalized(long)?.count == ClipboardRules.maximumLength,
               "Oversized text is cut to the stored maximum")

        let entry = ClipboardEntry(text: "line one\nline two\nline three")
        assert(entry.preview == "line one line two line three", "A preview is flattened onto one line")
        let wide = ClipboardEntry(text: String(repeating: "y", count: 200))
        assert(wide.preview.count == 141 && wide.preview.hasSuffix("…"), "A long preview ends in an ellipsis")
        print("PASS: text is trimmed, capped and previewed on one line")
    }

    static func inserting() {
        var entries: [ClipboardEntry] = []
        entries = ClipboardRules.inserting("alpha", at: Date(timeIntervalSince1970: 10), into: entries)
        entries = ClipboardRules.inserting("beta", at: Date(timeIntervalSince1970: 20), into: entries)
        assert(entries.map(\.text) == ["beta", "alpha"], "Newest sits on top")

        // Copying the same text again moves it up rather than duplicating it.
        entries = ClipboardRules.inserting("alpha", at: Date(timeIntervalSince1970: 30), into: entries)
        assert(entries.map(\.text) == ["alpha", "beta"], "Copying an old entry moves it to the top")
        assert(entries.count == 2, "…without adding a second copy")

        entries = ClipboardRules.inserting("   ", at: Date(), into: entries)
        assert(entries.count == 2, "Whitespace is not recorded")

        // A pin survives re-copying the text: the pin is about the text.
        entries = ClipboardRules.togglingPin(entries[0].id, in: entries)
        assert(entries[0].pinned)
        entries = ClipboardRules.inserting("alpha", at: Date(timeIntervalSince1970: 40), into: entries)
        assert(entries[0].pinned, "Re-copying pinned text keeps it pinned")
        print("PASS: copies dedupe by text, whitespace is ignored, and pins survive a re-copy")
    }

    static func ordering() {
        var entries: [ClipboardEntry] = []
        for (index, text) in ["one", "two", "three"].enumerated() {
            entries = ClipboardRules.inserting(text, at: Date(timeIntervalSince1970: Double(100 + index)), into: entries)
        }
        entries = ClipboardRules.togglingPin(entries[2].id, in: entries)
        assert(ClipboardRules.ordered(entries).map(\.text) == ["one", "three", "two"],
               "Pinned entries come first; the rest stay newest first")

        entries = ClipboardRules.removing(entries[1].id, from: entries)
        assert(!entries.contains { $0.text == "two" }, "Deleting takes the entry out")
        assert(ClipboardRules.removing(UUID(), from: entries) == entries, "Deleting something gone changes nothing")
        print("PASS: pinned first then newest, and delete is by identity")
    }

    static func trimming() {
        var entries: [ClipboardEntry] = []
        for index in 0..<(ClipboardRules.limit + 5) {
            entries = ClipboardRules.inserting("copy \(index)", at: Date(timeIntervalSince1970: Double(index)), into: entries)
        }
        assert(entries.count == ClipboardRules.limit, "The history stops at the limit")

        // Pinning is a promise: a pinned entry is never evicted by new copies.
        entries = ClipboardRules.togglingPin(entries.last!.id, in: entries)
        let pinnedID = entries.first { $0.pinned }!.id
        for index in 0..<10 {
            entries = ClipboardRules.inserting("later \(index)", at: Date(timeIntervalSince1970: 1_000 + Double(index)), into: entries)
        }
        assert(entries.contains { $0.id == pinnedID }, "A pinned entry survives the limit")
        assert(entries.filter { !$0.pinned }.count == ClipboardRules.limit,
               "…and the unpinned share still holds exactly the limit")
        print("PASS: the limit trims the oldest unpinned entries and never a pinned one")
    }

    static func storage() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("island-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        var entries: [ClipboardEntry] = []
        entries = ClipboardRules.inserting("CS2100 Notes (Hou Jin).pdf", at: Date(timeIntervalSince1970: 5), into: entries)
        entries = ClipboardRules.inserting("菜单", at: Date(timeIntervalSince1970: 6), into: entries)
        let target = entries.first { $0.text == "菜单" }!.id
        entries = ClipboardRules.togglingPin(target, in: entries)
        guard let data = ClipboardRules.encode(entries) else { return assert(false, "History must encode") }
        try? data.write(to: url)

        let reloaded = ClipboardRules.decode(try? Data(contentsOf: url))
        assert(reloaded == ClipboardRules.ordered(entries), "A round trip through the file changes nothing")
        assert(reloaded.first { $0.text == "菜单" }?.pinned == true, "Pins survive the round trip")
        assert(ClipboardRules.decode(nil).isEmpty, "No file means no history")
        assert(ClipboardRules.decode(Data("not json".utf8)).isEmpty, "A corrupt file is ignored, not fatal")

        let store = ClipboardStore(pasteboard: NSPasteboard.withUniqueName(), fileURL: url)
        assert(store.entries == reloaded, "The store loads what was written")
        print("PASS: history round-trips through its file and bad data is ignored")
    }

    static func capture() {
        let pasteboard = NSPasteboard.withUniqueName()
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("island-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = ClipboardStore(pasteboard: pasteboard, fileURL: url)
        assert(store.entries.isEmpty, "A fresh store starts empty")

        // Recording is off by default: a copy while it is off must not be kept.
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        store.capture()
        assert(store.entries.isEmpty, "Nothing is recorded while history is off")

        store.setRecording(true)
        pasteboard.clearContents()
        pasteboard.setString("first", forType: .string)
        store.capture()
        assert(store.entries.map(\.text) == ["first"], "A copy is picked up once recording is on")

        store.capture()
        assert(store.entries.count == 1, "Polling without a change records nothing")

        for marker in ["ConcealedType", "TransientType", "AutoGeneratedType"] {
            let excluded = NSPasteboard.PasteboardType("org.nspasteboard.\(marker)")
            pasteboard.declareTypes([.string, excluded], owner: nil)
            pasteboard.setString("secret-\(marker)", forType: .string)
            pasteboard.setString("", forType: excluded)
            store.capture()
            assert(store.entries.map(\.text) == ["first"], "\(marker) content must not enter history")
        }

        pasteboard.clearContents()
        pasteboard.setString("second", forType: .string)
        store.capture()
        assert(store.entries.map(\.text) == ["second", "first"], "The next copy goes on top")

        // Copying an entry back to the pasteboard is not a new entry.
        store.copy(store.entries[1])
        assert(store.entries.count == 2, "Putting an entry back on the pasteboard does not duplicate it")
        assert(pasteboard.string(forType: .string) == "first", "Clicking an entry really sets the pasteboard")

        store.setRecording(false)
        pasteboard.clearContents()
        pasteboard.setString("after", forType: .string)
        store.capture()
        assert(store.entries.count == 2, "Switching history off stops recording")
        assert(ClipboardRules.shouldPaste(pasteOnClick: true, trusted: true, optionHeld: false),
               "Paste-on-click fires when enabled, trusted, and Option is not held")
        assert(!ClipboardRules.shouldPaste(pasteOnClick: false, trusted: true, optionHeld: false))
        assert(!ClipboardRules.shouldPaste(pasteOnClick: true, trusted: false, optionHeld: false))
        assert(!ClipboardRules.shouldPaste(pasteOnClick: true, trusted: true, optionHeld: true),
               "Holding Option forces copy-only")
        let filterSamples = [
            ClipboardEntry(text: "SwiftUI Animation"),
            ClipboardEntry(text: "git commit -m"),
            ClipboardEntry(text: "https://developer.apple.com")
        ]
        assert(ClipboardRules.filtered(filterSamples, query: "   ") == filterSamples,
               "Blank query returns all entries")
        assert(ClipboardRules.filtered(filterSamples, query: "swift").map(\.text) == ["SwiftUI Animation"],
               "Filter matches case-insensitively")
        let firstID = filterSamples[0].id
        let secondID = filterSamples[1].id
        let thirdID = filterSamples[2].id
        assert(ClipboardRules.movedSelection(current: nil, in: filterSamples, delta: 1) == firstID)
        assert(ClipboardRules.movedSelection(current: firstID, in: filterSamples, delta: 1) == secondID)
        assert(ClipboardRules.movedSelection(current: thirdID, in: filterSamples, delta: 1) == thirdID,
               "Moving past the bottom clamps at the last item")
        assert(ClipboardRules.movedSelection(current: firstID, in: filterSamples, delta: -1) == firstID,
               "Moving past the top clamps at the first item")
        assert(ClipboardRules.detectedURL(in: "  https://developer.apple.com/documentation ")?.host == "developer.apple.com")
        assert(ClipboardRules.detectedURL(in: "not a url https://example.com") == nil)
        assert(ClipboardRules.detectedURL(in: "file:///tmp/test") == nil)
        let hex6 = ClipboardRules.detectedHexColor(in: " #5eead4 ")
        assert(hex6?.hex == "#5EEAD4" && abs((hex6?.r ?? 0) - (94.0 / 255.0)) < 0.001)
        let hex3 = ClipboardRules.detectedHexColor(in: "#f0a")
        assert(hex3?.hex == "#FF00AA")
        assert(ClipboardRules.detectedHexColor(in: "#12345") == nil)
        let dirtyURL = "https://example.com/item?id=42&utm_source=twitter&fbclid=abc123"
        assert(ClipboardRules.smartClean(dirtyURL)?.cleaned == "https://example.com/item?id=42",
               "smartClean strips tracking query params while preserving meaningful params")
        let compactJSON = "{\"a\":2,\"b\":1}"
        let prettyJSON = ClipboardRules.smartClean(compactJSON)
        assert(prettyJSON != nil && prettyJSON!.cleaned.contains("\n"), "Compact JSON pretty-prints")
        assert(ClipboardRules.smartClean(prettyJSON!.cleaned)?.cleaned == compactJSON, "Multiline JSON minifies")
        assert(ClipboardRules.smartClean("hello   \t  world\n\n\n\nnext")?.cleaned == "hello world\n\nnext",
               "Messy whitespace normalizes")
        var pinSamples = [
            ClipboardEntry(text: "pinned item", pinned: true),
            ClipboardEntry(text: "unpinned item", pinned: false)
        ]
        assert(ClipboardRules.filtered(pinSamples, query: "", pinnedOnly: true).map(\.text) == ["pinned item"],
               "pinnedOnly filter returns only pinned items")
        assert(ClipboardRules.filtered(pinSamples, query: "", filter: .pinned).map(\.text) == ["pinned item"],
               "Filter.pinned returns only pinned items")
        let mixedSamples = [
            ClipboardEntry(text: "https://apple.com/macos"),
            ClipboardEntry(text: "Image 300 × 200", image: "shot.png", contentHash: "abc"),
            ClipboardEntry(text: "Plain note")
        ]
        assert(ClipboardRules.filtered(mixedSamples, query: "", filter: .links).map(\.text) == ["https://apple.com/macos"],
               "Filter.links returns only http/https link entries")
        assert(ClipboardRules.filtered(mixedSamples, query: "", filter: .images).map(\.text) == ["Image 300 × 200"],
               "Filter.images returns only image entries")
        pinSamples = ClipboardRules.clearingUnpinned(pinSamples)
        assert(pinSamples.map(\.text) == ["pinned item"], "clearingUnpinned preserves pinned items")
        print("PASS: capture honours the switch, excludes sensitive pasteboards, and copying back never duplicates")
    }
}

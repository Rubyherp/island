import AppKit

/// Images in the clipboard history: the bytes, the dedupe hash, the label, the
/// copy-back, and the folder that must not grow without bound.
@main
struct ClipboardImageTests {
    static func root() -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("island-clip-img-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func png(_ width: Int, _ height: Int, _ color: NSColor) -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        color.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        image.unlockFocus()
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }

    static func main() {
        labels()
        dedupe()
        store()
        print("PASS: clipboard images — label, dedupe by bytes, copy back, files cleaned up")
    }

    static func labels() {
        let pink = png(240, 160, .systemPink)
        let rep = NSBitmapImageRep(data: pink)!
        // lockFocus renders at the display's scale, so the pixel size is what the
        // label must report — not the point size it was asked for.
        assert(rep.pixelsWide >= 240 && rep.pixelsHigh >= 160, "The test image is at least the size asked for")

        let label = "Image \(rep.pixelsWide) × \(rep.pixelsHigh)"
        let entry = ClipboardEntry(text: label, image: "abc.png", contentHash: "abc")
        assert(entry.isImage && entry.preview == label, "An image entry is labelled with its pixel size")
        assert(entry.identityKey == "abc", "Images identify by their bytes")

        let text = ClipboardEntry(text: "hello")
        assert(!text.isImage && text.identityKey == "hello", "Text still identifies by its text")
        print("PASS: an image entry carries a size label and identifies by its bytes")
    }

    static func dedupe() {
        let first = ClipboardEntry(text: "Image 240 × 160", date: Date(timeIntervalSince1970: 10),
                                   image: "a.png", contentHash: "hash-a")
        // Re-copying always happens later in time, which is what moves it up.
        let sameBytes = ClipboardEntry(text: "Image 240 × 160", date: Date(timeIntervalSince1970: 40),
                                       image: "a.png", contentHash: "hash-a")
        let other = ClipboardEntry(text: "Image 100 × 100", date: Date(timeIntervalSince1970: 30),
                                   image: "b.png", contentHash: "hash-b")

        var history = ClipboardRules.inserting(first, into: [])
        history = ClipboardRules.inserting(other, into: history)
        assert(history.count == 2, "A different picture is a second row")

        history = ClipboardRules.inserting(sameBytes, into: history)
        assert(history.count == 2, "The same picture copied twice is still one row")
        assert(history.first?.contentHash == "hash-a", "…and it moves back to the top")

        // Text and images share one history without colliding.
        history = ClipboardRules.inserting("Image 240 × 160", at: Date(timeIntervalSince1970: 40), into: history)
        assert(history.count == 3, "Text that happens to read like a label is still its own entry")
        print("PASS: pictures dedupe by bytes and never collide with text")
    }

    static func store() {
        let folder = root()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("clipboard.json")
        let pasteboard = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: pasteboard, fileURL: file)
        store.setRecording(true)

        let pink = png(240, 160, .systemPink)
        pasteboard.clearContents()
        pasteboard.setData(pink, forType: .png)
        store.capture()

        assert(store.entries.count == 1, "An image on the pasteboard is recorded")
        guard let entry = store.entries.first else { return }
        let expected = NSBitmapImageRep(data: pink)!
        assert(entry.isImage && entry.text == "Image \(expected.pixelsWide) × \(expected.pixelsHigh)",
               "…labelled with its pixel size")
        let imageFile = store.imageURL(for: entry)!
        assert(FileManager.default.fileExists(atPath: imageFile.path), "…and its bytes are on disk")

        // Copying it back puts a PNG on the pasteboard, so Paste works in Photos.
        pasteboard.clearContents()
        store.copy(entry)
        assert(pasteboard.data(forType: .png) != nil, "Copying an image entry writes PNG data back")
        assert(pasteboard.string(forType: .string) == nil, "…and not a text placeholder")
        assert(store.entries.count == 1, "Copying it back does not add a second row")

        // A TIFF-only source (Preview, older apps) still becomes an entry.
        let blue = png(80, 80, .systemBlue)
        let tiff = NSBitmapImageRep(data: blue)!.tiffRepresentation!
        pasteboard.clearContents()
        pasteboard.setData(tiff, forType: .tiff)
        store.capture()
        assert(store.entries.count == 2, "A TIFF-only image is converted and recorded")

        // Deleting the entry deletes the file, so the folder cannot grow.
        store.remove(entry)
        assert(!FileManager.default.fileExists(atPath: imageFile.path), "Deleting the row deletes the picture")

        // Oversized input is refused rather than saved.
        let before = store.entries.count
        store.recordImage(Data(repeating: 0, count: ClipboardRules.maximumImageBytes + 1))
        assert(store.entries.count == before, "An oversized image is skipped")

        // The history survives a relaunch with the images intact. The store writes on its own
        // queue, so the reload waits for the pending write rather than racing it — the same race
        // that made this assertion fail on a CI runner while passing on a quiet Mac.
        store.flushPendingWrites()
        let reloaded = ClipboardStore(pasteboard: NSPasteboard.withUniqueName(), fileURL: file)
        assert(reloaded.entries.count == before, "Image entries survive a reload")
        assert(reloaded.entries.allSatisfy { !$0.isImage || FileManager.default.fileExists(
            atPath: reloaded.imageURL(for: $0)!.path) }, "…with their files still there")

        // Clearing removes every picture.
        reloaded.clear()
        let left = (try? FileManager.default.contentsOfDirectory(atPath:
            folder.appendingPathComponent("clipboard-images").path)) ?? []
        assert(left.isEmpty, "Clear removes the image files too")
        print("PASS: images record, copy back as PNG, delete their files, and refuse anything oversized")
    }
}

import Foundation

/// The download row's arithmetic, and the watcher against a real temporary
/// folder: no browser, no permission, and no guessing at what a partial is.
@main
struct DownloadTests {
    static func main() {
        naming()
        numbers()
        speeds()
        folder()
        print("PASS: downloads — suffixes, names, fractions, speeds, and a live folder scan")
    }

    static func naming() {
        assert(DownloadRules.isPartial("Install.iso.crdownload"), "Chrome's suffix counts")
        assert(DownloadRules.isPartial("Movie.mov.download"), "Safari's suffix counts")
        assert(DownloadRules.isPartial("Archive.zip.part"), "Firefox's suffix counts")
        assert(DownloadRules.isPartial("SONG.MP3.CRDOWNLOAD"), "Suffixes are case-insensitive")
        assert(!DownloadRules.isPartial("Install.iso"), "A finished file is not a download")
        assert(!DownloadRules.isPartial("notes.download.txt"), "A suffix in the middle does not count")

        assert(DownloadRules.displayName("Install.iso.crdownload") == "Install.iso")
        assert(DownloadRules.displayName("Movie.mov.download") == "Movie.mov")
        assert(DownloadRules.displayName("Archive.zip.part") == "Archive.zip")
        assert(DownloadRules.displayName("plain.txt") == "plain.txt", "Nothing to strip is left alone")
        print("PASS: a partial is recognised by its suffix and named for what it will become")
    }

    static func numbers() {
        assert(DownloadRules.fraction(bytes: 50, total: 200) == 0.25)
        assert(DownloadRules.fraction(bytes: 300, total: 200) == 1, "Over-reported bytes clamp")
        assert(DownloadRules.fraction(bytes: 0, total: 200) == nil, "Nothing received is not a fraction")
        assert(DownloadRules.fraction(bytes: 50, total: nil) == nil, "Unknown total stays unknown")
        assert(DownloadRules.fraction(bytes: 50, total: 0) == nil, "A zero total cannot divide")

        assert(DownloadRules.percentText(bytes: 50, total: 200) == "25%")
        assert(DownloadRules.percentText(bytes: 199, total: 200) == "100%", "Rounding never says 99% at the end")
        assert(DownloadRules.percentText(bytes: 50, total: nil) == nil)

        assert(DownloadRules.bytesText(0).contains("Zero") || DownloadRules.bytesText(0).contains("0"),
               "Zero bytes still formats")
        assert(DownloadRules.bytesText(5_000_000).contains("MB"), "Five million bytes reads in MB")

        assert(DownloadRules.etaText(bytes: 100, total: 100_100, speed: 50_000) == "2s left")
        assert(DownloadRules.etaText(bytes: 0, total: 600_000, speed: 10_000) == "1m left")
        assert(DownloadRules.etaText(bytes: 100, total: nil, speed: 500) == nil, "No total, no estimate")
        assert(DownloadRules.etaText(bytes: 100, total: 100_100, speed: 0) == nil, "No speed, no estimate")
        assert(DownloadRules.etaText(bytes: 1100, total: 1100, speed: 50_000) == nil, "Finished needs no estimate")
        print("PASS: fractions, percentages and estimates stay honest when the total is unknown")
    }

    static func speeds() {
        assert(DownloadRules.speedText(0) == nil, "A stalled transfer shows no rate")
        assert(DownloadRules.speedText(999) == nil, "Under a kilobyte is noise")
        assert(DownloadRules.speedText(2_400_000)?.hasSuffix("/s") == true)

        let first = DownloadRules.speed(previous: 0, bytes: 1_000, lastBytes: 0, seconds: 1)
        assert(first == 1_000, "The first sample is the rate itself")
        let smoothed = DownloadRules.speed(previous: 1_000, bytes: 3_000, lastBytes: 1_000, seconds: 1)
        assert(smoothed > 1_000 && smoothed < 2_000, "Later samples are smoothed, not jumped to")
        assert(DownloadRules.speed(previous: 900, bytes: 500, lastBytes: 900, seconds: 1) == 900,
               "Bytes going backwards keeps the old rate instead of a negative one")
        assert(DownloadRules.speed(previous: 900, bytes: 1_200, lastBytes: 900, seconds: 0) == 900,
               "No elapsed time keeps the old rate")
        print("PASS: the speed is smoothed and never negative")
    }

    static func folder() {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("island-downloads-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // A finished file must never appear in the list.
        FileManager.default.createFile(atPath: folder.appendingPathComponent("already.zip").path,
                                       contents: Data(repeating: 1, count: 100))

        // Chrome-style: a partial with bytes and no total.
        let partial = folder.appendingPathComponent("Big.iso.crdownload")
        FileManager.default.createFile(atPath: partial.path, contents: Data(repeating: 2, count: 2_048))

        // Safari-style: a package with a payload and the total it was promised.
        let package = folder.appendingPathComponent("Movie.mov.download", isDirectory: true)
        try? FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: package.appendingPathComponent("Movie.mov").path,
                                       contents: Data(repeating: 3, count: 512))
        let plist = ["DownloadEntryProgressTotalToLoad": 4_096] as [String: Any]
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: package.appendingPathComponent("Info.plist"))
        }

        let watcher = DownloadsWatcher(folder: folder)
        var finishedEvents: [CompletedDownload] = []
        watcher.onComplete = { finishedEvents.append($0) }
        assert(!watcher.progressTimerActive, "A fresh watcher does not tick a progress timer")
        watcher.start()
        watcher.scanNow()
        // The published list is handed over on the main queue.
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        assert(watcher.progressTimerActive, "Active partial downloads start the 1s progress timer")
        assert(watcher.completed.isEmpty, "Pre-existing finished files are not reported as newly completed")

        let items = watcher.items
        assert(items.count == 2, "Only the two partials are listed")
        guard let iso = items.first(where: { $0.name == "Big.iso" }) else {
            assertionFailure("The Chrome partial is listed under its final name")
            return
        }
        assert(iso.bytes == 2_048 && iso.total == nil, "Its bytes come from disk and its total is unknown")
        guard let movie = items.first(where: { $0.name == "Movie.mov" }) else {
            assertionFailure("The Safari package is listed under its final name")
            return
        }
        assert(movie.bytes == 512 && movie.total == 4_096, "The package reports its payload and promised size")
        assert(DownloadRules.percentText(bytes: movie.bytes, total: movie.total) == "13%")

        // Finishing the transfer renames the file; the row leaves in-flight items and enters completed.
        try? FileManager.default.moveItem(at: partial, to: folder.appendingPathComponent("Big.iso"))
        watcher.scanNow()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        assert(watcher.items.count == 1 && watcher.items.first?.name == "Movie.mov",
               "A renamed file leaves the active in-flight list on the next scan")
        assert(watcher.completed.count == 1 && watcher.completed.first?.name == "Big.iso",
               "A finished transfer is recorded in completed downloads")
        assert(finishedEvents.count == 1 && finishedEvents.first?.name == "Big.iso",
               "onComplete fires once when a watched partial lands on disk")
        assert(DownloadRules.isPartial("Big.iso") == false, "…and none of it is left behind as a partial")
        assert(DownloadRules.isArchive(URL(fileURLWithPath: "/tmp/Archive.zip")))
        assert(!DownloadRules.isArchive(URL(fileURLWithPath: "/tmp/Big.iso")))
        // Removing a partial without a finished file on disk is a cancellation, not a completion.
        try? FileManager.default.removeItem(at: package)
        watcher.scanNow()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        assert(watcher.items.isEmpty && !watcher.progressTimerActive,
               "When the last partial finishes, the 1s progress timer stops")
        assert(watcher.completed.count == 1 && finishedEvents.count == 1,
               "A cancelled partial does not count as completed")
        watcher.clearCompleted()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        assert(watcher.completed.isEmpty, "Clearing completed downloads empties the completed list")
        watcher.stop()

        try? FileManager.default.removeItem(at: folder)
        print("PASS: a real folder scan sees partials, is blind to finished files, and empties on rename")
    }
}

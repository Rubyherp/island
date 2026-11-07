import Foundation
import Combine

/// Watches `~/Downloads` for files a browser is still writing. No permission is
/// involved: the folder is the user's own, and the suffix a browser leaves on a
/// partial transfer is public knowledge.
///
/// A finished download is renamed by the browser, so an entry disappearing *is*
/// the completion signal. The list is therefore only ever "in flight" — nothing
/// has to be dismissed, and a cancelled download leaves the same way.
final class DownloadsWatcher: ObservableObject {
    /// Newest activity first, ready to draw.
    @Published private(set) var items: [DownloadItem] = []
    /// Downloads that were tracked in flight and landed as finished files in `~/Downloads`.
    @Published private(set) var completed: [CompletedDownload] = []
    var onComplete: ((CompletedDownload) -> Void)?

    private let folder: URL?
    private let queue = DispatchQueue(label: "local.island.downloads", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var source: DispatchSourceFileSystemObject?
    /// bytes, when the sample was taken, smoothed speed — per partial path.
    private var samples: [String: (bytes: Int64, at: Date, speed: Double)] = [:]
    private var trackedCompleted: [CompletedDownload] = []
    private var reading = false
    private var running = false
    private(set) var progressTimerActive = false
    private let maximumItems = 12

    init(folder: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
        self.folder = folder
    }

    deinit {
        timer?.cancel()
        source?.cancel()
    }

    /// Watching continues while the app runs: a download can start from the
    /// browser without Island being open, and the wing should already know.
    func start() {
        guard let folder, !running else { return }
        running = true
        let descriptor = open(folder.path, O_EVTONLY)
        if descriptor >= 0 {
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                                   eventMask: [.write, .rename],
                                                                   queue: queue)
            watcher.setEventHandler { [weak self] in self?.scan() }
            watcher.setCancelHandler { close(descriptor) }
            watcher.resume()
            source = watcher
        }
        scan()
    }

    func stop() {
        running = false
        timer?.cancel(); timer = nil
        progressTimerActive = false
        source?.cancel(); source = nil
        samples = [:]
        trackedCompleted = []
        DispatchQueue.main.async {
            self.items = []
            self.completed = []
        }
    }

    func clearCompleted() {
        queue.async { [weak self] in
            guard let self else { return }
            self.trackedCompleted = []
            DispatchQueue.main.async { self.completed = [] }
        }
    }

    func removeCompleted(_ id: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.trackedCompleted.removeAll { $0.id == id }
            let snapshot = self.trackedCompleted
            DispatchQueue.main.async { self.completed = snapshot }
        }
    }

    /// Test seam: one sample, synchronously, from a folder given at init.
    func scanNow() { queue.sync { scan() } }

    private func scan() {
        guard let folder, !reading else { return }
        reading = true
        defer { reading = false }

        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey,
                                      .contentModificationDateKey, .isSymbolicLinkKey]
        let entries = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                    includingPropertiesForKeys: keys,
                                                                    options: [.skipsHiddenFiles])) ?? []
        let now = Date()
        var found: [DownloadItem] = []

        for entry in entries {
            let name = entry.lastPathComponent
            guard DownloadRules.isPartial(name) else { continue }
            guard let values = try? entry.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true else { continue }

            var bytes: Int64 = 0
            var total: Int64?
            if values.isDirectory == true {
                // Safari keeps its transfer in a `.download` package: the bytes
                // are the payload inside it, and its Info.plist knows the size the
                // server promised.
                bytes = payloadBytes(in: entry, expected: DownloadRules.displayName(name))
                total = safariTotal(in: entry)
            } else {
                bytes = Int64(values.fileSize ?? 0)
            }

            let previous = samples[entry.path]
            let speed = previous.map {
                DownloadRules.speed(previous: $0.speed, bytes: bytes, lastBytes: $0.bytes,
                                    seconds: now.timeIntervalSince($0.at))
            } ?? 0
            samples[entry.path] = (bytes, now, speed)

            found.append(DownloadItem(id: entry.path,
                                      name: DownloadRules.displayName(name),
                                      bytes: bytes,
                                      total: total,
                                      speed: speed,
                                      modified: values.contentModificationDate ?? now))
        }

        // Forget the samples of files that finished, so a re-download starts
        // with a fresh speed rather than inheriting an old one.
        let live = Set(found.map(\.id))
        var newlyCompleted: [CompletedDownload] = []
        for (partialPath, lastSample) in samples where !live.contains(partialPath) {
            let partialName = (partialPath as NSString).lastPathComponent
            let targetName = DownloadRules.displayName(partialName)
            guard !targetName.isEmpty, targetName != partialName else { continue }
            let targetURL = folder.appendingPathComponent(targetName)
            guard let targetValues = try? targetURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  targetValues.isRegularFile == true else { continue }
            let finalBytes = max(lastSample.bytes, Int64(targetValues.fileSize ?? 0))
            let finished = CompletedDownload(id: targetURL.path,
                                             url: targetURL,
                                             name: targetName,
                                             bytes: finalBytes,
                                             completedAt: now)
            trackedCompleted = DownloadRules.insertingCompleted(finished, into: trackedCompleted)
            newlyCompleted.append(finished)
        }
        trackedCompleted = trackedCompleted.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        samples = samples.filter { live.contains($0.key) }
        setProgressTimer(active: source == nil || !found.isEmpty)

        let list = Array(DownloadRules.sorted(found).prefix(maximumItems))
        let completedList = trackedCompleted
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.items != list { self.items = list }
            if self.completed != completedList { self.completed = completedList }
            for item in newlyCompleted {
                self.onComplete?(item)
            }
        }
    }

    /// Directory events wake an idle watcher. The timer exists only while a
    /// partial needs progress/rate samples (or as a fallback if watching failed).
    private func setProgressTimer(active: Bool) {
        guard running else { return }
        if active {
            guard timer == nil else { return }
            let ticker = DispatchSource.makeTimerSource(queue: queue)
            ticker.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(150))
            ticker.setEventHandler { [weak self] in self?.scan() }
            ticker.resume()
            timer = ticker
            progressTimerActive = true
        } else {
            timer?.cancel()
            timer = nil
            progressTimerActive = false
        }
    }

    /// The bytes inside a `.download` package. Safari names the payload after the
    /// file it will become, so that one wins; anything else in there is Safari's
    /// own bookkeeping and must not be counted as downloaded data.
    private func payloadBytes(in package: URL, expected: String) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        let contents = (try? FileManager.default.contentsOfDirectory(at: package,
                                                                    includingPropertiesForKeys: Array(keys),
                                                                    options: [.skipsHiddenFiles])) ?? []
        if let payload = contents.first(where: { $0.lastPathComponent == expected }),
           let values = try? payload.resourceValues(forKeys: keys), values.isRegularFile == true {
            return Int64(values.fileSize ?? 0)
        }
        var total: Int64 = 0
        for file in contents where file.lastPathComponent != "Info.plist" {
            guard let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    /// Safari's own bookkeeping, when it is there. Any read failure means the
    /// size is simply unknown, which the row already draws as an unmeasured bar.
    private func safariTotal(in package: URL) -> Int64? {
        let plist = package.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dictionary = object as? [String: Any] else { return nil }
        for key in ["DownloadEntryProgressTotalToLoad", "DownloadEntryBytesTotal"] {
            if let number = dictionary[key] as? NSNumber, number.int64Value > 0 {
                return number.int64Value
            }
        }
        return nil
    }
}

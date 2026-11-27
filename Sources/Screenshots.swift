import AppKit
import Combine
import ImageIO

/// Reads the folder macOS writes screenshots to, and watches it while the section is open.
///
/// Nothing here asks for a broad permission: a folder inside the home directory is readable.
/// The default `~/Desktop` is the one case where macOS may ask once, and it asks on the read that
/// follows the button the person pressed — never at launch.
final class ScreenshotStore: ObservableObject {
    enum Access: Equatable {
        /// Not turned on: the section explains what it would read and waits.
        case off
        /// Read, and everything found is listed (possibly nothing).
        case ready
        /// The folder exists but macOS would not hand it over.
        case denied
    }

    @Published private(set) var items: [ScreenshotItem] = []
    @Published private(set) var access: Access = .off
    @Published private(set) var folder: URL = ScreenshotRules.folder()
    @Published private(set) var todayCount = 0

    private let queue = DispatchQueue(label: "local.island.screenshots", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private let defaults = UserDefaults.standard

    var enabled: Bool { defaults.bool(forKey: "screenshotsOn") }

    func turnOn() {
        defaults.set(true, forKey: "screenshotsOn")
        start()
    }

    func turnOff() {
        defaults.set(false, forKey: "screenshotsOn")
        stop()
        DispatchQueue.main.async {
            self.items = []
            self.todayCount = 0
            self.access = .off
        }
    }

    /// Called when the section appears. A screenshot can land while Island is running and nothing
    /// else would notice, so the folder is watched as well as read.
    func start() {
        guard enabled else { return }
        folder = ScreenshotRules.folder()
        watch()
        scan()
    }

    func stop() {
        pending?.cancel()
        pending = nil
        source?.cancel()
        source = nil
    }

    /// After macOS has been given the folder, the same read succeeds.
    func retry() { scan() }

    func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    func reveal(_ item: ScreenshotItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func open(_ item: ScreenshotItem) {
        NSWorkspace.shared.open(item.url)
    }

    @discardableResult
    func trash(_ item: ScreenshotItem) -> Bool {
        do {
            try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            items.removeAll { $0.id == item.id }
            todayCount = ScreenshotRules.todayCount(items, now: Date())
            scheduleScan()
            return true
        } catch {
            return false
        }
    }

    /// Puts the picture itself on the pasteboard, not its path: what you get when you paste into
    /// a message is the picture, which is what a screenshot is for. PNG for fidelity and TIFF for
    /// the apps that only ask for that, from one decode so any format macOS saved copies the same.
    @discardableResult
    func copy(_ item: ScreenshotItem) -> Bool {
        guard let image = NSImage(contentsOf: item.url),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        pasteboard.setData(tiff, forType: .tiff)
        return true
    }

    // MARK: - Reading

    private func watch() {
        source?.cancel()
        source = nil
        // `open` is also this store's action for a file, so the syscall needs its module.
        let descriptor = Darwin.open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            DispatchQueue.main.async { self.access = .denied }
            return
        }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write, .rename],
                                                               queue: queue)
        watcher.setEventHandler { [weak self] in self?.scheduleScan() }
        watcher.setCancelHandler { close(descriptor) }
        watcher.resume()
        source = watcher
    }

    /// A screenshot arrives as a create, a rename and a metadata write; one scan per burst.
    private func scheduleScan() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        pending = work
        queue.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func scan() {
        let folder = self.folder
        // A folder that does not exist yet is not a permission problem: it is an empty tab.
        guard FileManager.default.fileExists(atPath: folder.path) else {
            DispatchQueue.main.async {
                self.items = []
                self.todayCount = 0
                self.access = .ready
            }
            return
        }
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles])
        } catch {
            DispatchQueue.main.async { self.access = .denied }
            return
        }

        var found: [ScreenshotItem] = []
        for url in contents where ScreenshotRules.isScreenshot(url.lastPathComponent) {
            let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
            let created = values?.creationDate ?? .distantPast
            let pixels = Self.pixels(of: url)
            found.append(ScreenshotItem(id: url.lastPathComponent,
                                        url: url,
                                        taken: ScreenshotRules.took(url.lastPathComponent, created: created),
                                        width: pixels.width,
                                        height: pixels.height,
                                        bytes: values?.fileSize ?? 0))
        }
        let recent = ScreenshotRules.recent(found)
        let today = ScreenshotRules.todayCount(found, now: Date())
        DispatchQueue.main.async {
            self.items = recent
            self.todayCount = today
            self.access = .ready
        }
    }

    /// Pixel dimensions straight from the image header, so a 2 MB PNG is never decoded just to be
    /// measured for a 34×24 thumbnail.
    private static func pixels(of url: URL) -> (width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return (0, 0)
        }
        return (properties[kCGImagePropertyPixelWidth] as? Int ?? 0,
                properties[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }
}

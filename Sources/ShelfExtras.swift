import AppKit
import SwiftUI
import QuickLookUI
import QuickLookThumbnailing

final class ShelfThumbnail: ObservableObject {
    @Published var image: NSImage?
    private var request: QLThumbnailGenerator.Request?
    func load(_ url: URL) {
        guard request == nil else { return }
        image = NSWorkspace.shared.icon(forFile: url.path)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: NSSize(width: 40, height: 40), scale: 2, representationTypes: .all)
        self.request = request
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] thumbnail, _ in
            DispatchQueue.main.async {
                guard let self, self.request === request, let thumbnail else { return }
                self.image = thumbnail.nsImage
            }
        }
    }
    func cancel() { if let request { QLThumbnailGenerator.shared.cancel(request) }; request = nil }
    deinit { cancel() }
}

struct ShelfThumbnailView: View {
    let url: URL
    @StateObject private var thumbnail = ShelfThumbnail()
    var body: some View {
        Group {
            if let image = thumbnail.image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: "doc") }
        }.frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 5))
            .onAppear { thumbnail.load(url) }.onDisappear { thumbnail.cancel() }
            .accessibilityHidden(true)
    }
}

final class ShelfPreviewController: NSObject, ObservableObject, NSWindowDelegate {
    @Published var urls: [URL] = []
    @Published var index = 0
    private(set) var window: NSWindow?
    func show(_ urls: [URL], title: String = "Shelf Preview") {
        close()
        guard !urls.isEmpty else { return }
        self.urls = urls; index = 0
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.title = title; window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: ShelfPreviewView(controller: self))
        window.minSize = NSSize(width: 360, height: 260)
        self.window = window; window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func close() { window?.close(); window = nil; urls = []; index = 0 }
    func windowWillClose(_ notification: Notification) { window = nil; urls = []; index = 0 }
}

struct NativeFilePreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.autostarts = false; view.shouldCloseWithWindow = false
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: QLPreviewView, context: Context) {
        if view.previewItem?.previewItemURL != url { view.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) { view.close() }
}

struct ShelfPreviewView: View {
    @ObservedObject var controller: ShelfPreviewController
    @State private var copied = false
    var body: some View {
        VStack(spacing: 0) {
            if controller.urls.indices.contains(controller.index) {
                let url = controller.urls[controller.index]
                HStack(spacing: 8) {
                    Text(url.lastPathComponent).lineLimit(1)
                    Spacer()
                    if controller.urls.count > 1 {
                        Button { controller.index = max(0, controller.index - 1) } label: { Image(systemName: "chevron.left") }.disabled(controller.index == 0).accessibilityLabel("Previous preview")
                        Text("\(controller.index + 1) / \(controller.urls.count)").monospacedDigit()
                        Button { controller.index = min(controller.urls.count - 1, controller.index + 1) } label: { Image(systemName: "chevron.right") }.disabled(controller.index + 1 >= controller.urls.count).accessibilityLabel("Next preview")
                    }
                    Button(copied ? "Copied" : "Copy") {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.writeObjects([url as NSURL])
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                    }
                    Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Button("Open") { NSWorkspace.shared.open(url) }
                }.padding(12)
                NativeFilePreview(url: url).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).environment(\.colorScheme, .dark)
    }
}

struct ShelfAirDropButton: NSViewRepresentable {
    @ObservedObject var model: IslandState
    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "AirDrop", target: context.coordinator, action: #selector(Coordinator.show(_:)))
        button.bezelStyle = .rounded; button.controlSize = .small; button.font = .systemFont(ofSize: 10)
        button.image = NSImage(systemSymbolName: "airdrop", accessibilityDescription: nil)
        return button
    }
    func updateNSView(_ view: NSButton, context: Context) {
        view.isEnabled = !model.selectedFiles.isEmpty
        view.setAccessibilityLabel("AirDrop selected files")
    }
    final class Coordinator: NSObject, NSSharingServicePickerDelegate {
        let model: IslandState
        var picker: NSSharingServicePicker?
        init(_ model: IslandState) { self.model = model }
        @objc func show(_ sender: NSButton) {
            let files = model.availableSelection()
            guard !files.isEmpty else { return }
            model.interacting = true
            let picker = NSSharingServicePicker(items: files)
            self.picker = picker; picker.delegate = self
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, sharingServicesForItems items: [Any], proposedSharingServices proposedServices: [NSSharingService]) -> [NSSharingService] {
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else { return [] }
            return [service]
        }
        @available(macOS 15.0, *)
        func sharingServicePickerCollaborationModeRestrictions(_ sharingServicePicker: NSSharingServicePicker) -> [NSSharingServicePicker.CollaborationModeRestriction]? {
            [NSSharingServicePicker.CollaborationModeRestriction(disabledMode: .collaborate)]
        }
        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
            model.interacting = false; picker = nil
        }
    }
}

extension IslandState {
    var selectedFiles: [URL] { files.filter { shelfSelection.contains($0) } }
    func selectFile(_ url: URL, modifiers: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        shelfSelection = ShelfSelection.select(url, files: files, selected: shelfSelection, anchor: shelfAnchor,
                                               extend: modifiers.contains(.shift), toggle: modifiers.contains(.command))
        if !modifiers.contains(.shift) { shelfAnchor = url }
        onShelfFocus?()
    }
    func availableSelection() -> [URL] {
        let targets = selectedFiles
        var available: [URL] = []
        var missing = 0
        for url in targets {
            if let resolved = resolveShelfFile(url) {
                available.append(resolved)
            } else {
                missing += 1
            }
        }
        if missing > 0 { setShelfNotice(missing == 1 ? "1 file no longer on disk" : "\(missing) files no longer on disk") }
        return available
    }
    func previewSelection() {
        if shelfSelection.isEmpty, let first = files.first { shelfSelection = [first]; shelfAnchor = first }
        let available = availableSelection()
        if !available.isEmpty { onShelfPreview?(available) }
    }
    func previewFile(_ url: URL) {
        guard let resolved = resolveShelfFile(url) else {
            setShelfNotice("File no longer on disk")
            return
        }
        shelfSelection = [resolved]
        shelfAnchor = resolved
        onShelfPreview?([resolved])
    }
    @discardableResult
    func copySingleFileToPasteboard(_ url: URL) -> Bool {
        guard let resolved = resolveShelfFile(url) else {
            setShelfNotice("File no longer on disk")
            return false
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([resolved as NSURL])
        feedback(.control)
        setShelfNotice("Copied \(resolved.lastPathComponent)")
        return true
    }
    @discardableResult
    func copySingleFilePath(_ url: URL) -> Bool {
        guard let resolved = resolveShelfFile(url) else {
            setShelfNotice("File no longer on disk")
            return false
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(resolved.path, forType: .string)
        feedback(.control)
        setShelfNotice("Copied path")
        return true
    }
    func removeSelection() {
        let selected = shelfSelection
        files.removeAll { selected.contains($0) }
        for url in selected {
            fileIcons.removeValue(forKey: url)
            shelfBookmarks.removeValue(forKey: url.path)
        }
        shelfSelection = []; shelfAnchor = nil; saveShelf()
    }
    var shelfSummaryText: String {
        ShelfRules.summaryText(files: files, selected: shelfSelection) { url in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey]) else { return nil }
            if let size = values.fileSize { return Int64(size) }
            if let allocated = values.totalFileAllocatedSize { return Int64(allocated) }
            return nil
        }
    }
    func copySelectionToPasteboard() {
        let targets = shelfSelection.isEmpty ? files : selectedFiles
        let available = targets.compactMap { resolveShelfFile($0) }
        guard !available.isEmpty else {
            setShelfNotice("File no longer on disk")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(available as [NSURL])
        feedback(.control)
        setShelfNotice("Copied \(available.count) file\(available.count == 1 ? "" : "s")")
    }
    func copySelectionPaths() {
        let targets = shelfSelection.isEmpty ? files : selectedFiles
        let available = targets.compactMap { resolveShelfFile($0) }
        guard !available.isEmpty else {
            setShelfNotice("File no longer on disk")
            return
        }
        let joined = available.map(\.path).joined(separator: "\n")
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(joined, forType: .string)
        feedback(.control)
        setShelfNotice("Copied \(available.count) path\(available.count == 1 ? "" : "s")")
        showGestureHint(notice)
    }
    var canMergeSelectionToPDF: Bool {
        let targets = shelfSelection.isEmpty ? files : selectedFiles
        let valid = targets.filter { ImageActions.isPDFOrImage($0) }
        return valid.count >= 2 || (valid.count == 1 && ImageActions.isImage(valid[0]))
    }
    func mergeSelectionToPDF() {
        let targets = shelfSelection.isEmpty ? files : selectedFiles
        let available = targets.compactMap { resolveShelfFile($0) }
        // The shelf reads newest first; the PDF reads oldest first, so page one is the earliest of
        // the selection rather than the latest.
        let valid = ShelfRules.pageOrder(available.filter { ImageActions.isPDFOrImage($0) })
        guard !valid.isEmpty else {
            setShelfNotice("Select images or PDFs")
            return
        }
        setShelfNotice("Building PDF…", duration: 6.0)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let mergedURL = ImageActions.mergeToPDF(valid)
            DispatchQueue.main.async {
                guard let self else { return }
                if let mergedURL {
                    self.addFiles([mergedURL])
                    self.shelfSelection = [mergedURL]
                    self.shelfAnchor = mergedURL
                    self.feedback(.control)
                    self.setShelfNotice("Saved \(mergedURL.lastPathComponent)")
                    self.showGestureHint(self.notice)
                } else {
                    self.setShelfNotice("Couldn’t merge PDF")
                }
            }
        }
    }
    func archiveSelection() {
        let targets = shelfSelection.isEmpty ? files : selectedFiles
        let available = targets.compactMap { resolveShelfFile($0) }
        guard !available.isEmpty,
              let destination = ShelfRules.archiveDestination(for: available, exists: { FileManager.default.fileExists(atPath: $0.path) }) else {
            setShelfNotice("Couldn’t prepare archive")
            return
        }
        setShelfNotice("Archiving…", duration: 6.0)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("island-zip-\(UUID().uuidString)")
            var ok = false
            do {
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                for url in available {
                    let link = tempDir.appendingPathComponent(url.lastPathComponent)
                    try? FileManager.default.removeItem(at: link)
                    try FileManager.default.copyItem(at: url, to: link)
                }
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                proc.arguments = ["-c", "-k", "--sequesterRsrc", tempDir.path, destination.path]
                try proc.run()
                proc.waitUntilExit()
                ok = (proc.terminationStatus == 0 && FileManager.default.fileExists(atPath: destination.path))
            } catch {
                ok = false
            }
            try? FileManager.default.removeItem(at: tempDir)
            DispatchQueue.main.async {
                guard let self else { return }
                if ok {
                    self.addFiles([destination])
                    self.shelfSelection = [destination]
                    self.shelfAnchor = destination
                    self.feedback(.control)
                    self.setShelfNotice("Saved \(destination.lastPathComponent)")
                } else {
                    self.setShelfNotice("Couldn’t create archive")
                }
            }
        }
    }
}

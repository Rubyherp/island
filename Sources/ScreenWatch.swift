import AppKit
import SwiftUI
import ScreenCaptureKit
import CoreMedia
import CoreImage

struct WatchWindowInfo: Identifiable, Equatable {
    let id: CGWindowID
    let name: String
    let appName: String
    let appBundleID: String
    let appIcon: NSImage?
    let frame: CGRect
    let scWindow: SCWindow

    static func == (lhs: WatchWindowInfo, rhs: WatchWindowInfo) -> Bool {
        lhs.id == rhs.id
    }
}

final class ScreenWatchManager: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate {
    @Published private(set) var hasPermission: Bool = true
    @Published private(set) var availableWindows: [WatchWindowInfo] = []
    @Published private(set) var activeTarget: WatchWindowInfo? = nil
    @Published private(set) var currentFrame: NSImage? = nil
    @Published private(set) var isStreaming: Bool = false
    @Published private(set) var isFrozen: Bool = false
    @Published private(set) var shutterFlash: Bool = false
    @Published private(set) var errorMessage: String? = nil
    @Published private(set) var isLoadingWindows: Bool = false

    private var stream: SCStream?
    private var streamConfiguration: SCStreamConfiguration?
    private var isThrottled = false
    private let captureQueue = DispatchQueue(label: "local.island.screencapture", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var isDispatched = false
    private var activeObserver: NSObjectProtocol?

    override init() {
        super.init()
        hasPermission = CGPreflightScreenCaptureAccess()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.isStreaming else { return }
            if !self.hasPermission || self.availableWindows.isEmpty {
                self.refreshWindows()
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    @discardableResult
    func checkPermission() -> Bool {
        let granted = CGPreflightScreenCaptureAccess()
        if Thread.isMainThread {
            hasPermission = granted
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.hasPermission = granted
            }
        }
        return granted
    }

    func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.refreshWindows()
        }
    }

    func refreshWindows() {
        if Thread.isMainThread {
            isLoadingWindows = true
        } else {
            DispatchQueue.main.async { [weak self] in self?.isLoadingWindows = true }
        }

        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                let myPID = ProcessInfo.processInfo.processIdentifier
                let myBundleID = Bundle.main.bundleIdentifier ?? ""
                let excludedApps: Set<String> = [
                    "Window Server", "CursorUIViewService", "AutoFill", "Control Center",
                    "Notification Center", "Dock", "SystemUIServer", "Spotlight", "loginwindow"
                ]

                var windows: [WatchWindowInfo] = []
                var seenAppUntitled = Set<String>()

                for win in content.windows {
                    guard win.windowLayer == 0 else { continue }
                    let app = win.owningApplication
                    let pid = app?.processID ?? 0
                    let bundleID = app?.bundleIdentifier ?? ""
                    let isIsland = (pid == myPID || (!myBundleID.isEmpty && bundleID == myBundleID))

                    let rawTitle = (win.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawApp = (app?.applicationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !excludedApps.contains(rawApp) else { continue }

                    if pid > 0, let running = NSRunningApplication(processIdentifier: pid) {
                        guard running.activationPolicy == .regular else { continue }
                    }

                    let w = win.frame.width
                    let h = win.frame.height

                    guard ScreenWatchRules.shouldIncludeWindow(
                        title: rawTitle,
                        appName: rawApp,
                        width: w,
                        height: h,
                        isIsland: isIsland
                    ) else { continue }

                    if rawTitle.isEmpty {
                        // Keep at most one fallback untitled window per app
                        guard seenAppUntitled.insert(rawApp).inserted else { continue }
                    }

                    let displayName = rawTitle.isEmpty ? rawApp : rawTitle
                    var icon: NSImage? = nil
                    if !bundleID.isEmpty, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                        icon = NSWorkspace.shared.icon(forFile: appURL.path)
                    }

                    windows.append(WatchWindowInfo(
                        id: win.windowID,
                        name: displayName,
                        appName: rawApp,
                        appBundleID: bundleID,
                        appIcon: icon,
                        frame: win.frame,
                        scWindow: win
                    ))
                }

                // Prefer titled windows first, then sort alphabetically by app and window title
                windows.sort { a, b in
                    let aTitled = a.name != a.appName
                    let bTitled = b.name != b.appName
                    if aTitled != bTitled { return aTitled }
                    if a.appName != b.appName { return a.appName < b.appName }
                    return a.name < b.name
                }

                let finalWindows = windows
                await MainActor.run {
                    self.hasPermission = true
                    self.errorMessage = nil
                    self.availableWindows = finalWindows
                    self.isLoadingWindows = false
                }
            } catch {
                await MainActor.run {
                    self.hasPermission = CGPreflightScreenCaptureAccess()
                    self.errorMessage = error.localizedDescription
                    self.availableWindows = []
                    self.isLoadingWindows = false
                }
            }
        }
    }

    func startWatching(target: WatchWindowInfo) {
        stopWatching()

        let dims = ScreenWatchRules.targetDimensions(
            windowWidth: target.frame.width,
            windowHeight: target.frame.height
        )

        let config = SCStreamConfiguration()
        config.width = dims.width
        config.height = dims.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: ScreenWatchRules.frameRate(panelVisible: true))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.scalesToFit = true

        let filter = SCContentFilter(desktopIndependentWindow: target.scWindow)
        let scStream = SCStream(filter: filter, configuration: config, delegate: self)

        do {
            try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
            self.stream = scStream
            self.streamConfiguration = config
            self.isThrottled = false
            self.activeTarget = target
            self.isStreaming = true
            self.errorMessage = nil

            // Capture an immediate initial frame so static windows display right away
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { [weak self] cgImage, _ in
                guard let self, let cgImage else { return }
                let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                DispatchQueue.main.async {
                    if self.isStreaming && self.currentFrame == nil {
                        self.currentFrame = image
                    }
                }
            }

            scStream.startCapture { [weak self] error in
                if let error = error {
                    DispatchQueue.main.async {
                        self?.errorMessage = error.localizedDescription
                        self?.stopWatching()
                    }
                }
            }
        } catch {
            self.errorMessage = error.localizedDescription
            self.stopWatching()
        }
    }

    /// The panel and its hover preview are the only places a watched window is drawn, so the
    /// stream is asked for ten frames a second only while one of them is on screen. Collapsed,
    /// one frame a second still feeds the peek and the OCR path at a tenth of the conversion work.
    func setPanelVisible(_ visible: Bool) {
        let throttle = !visible
        guard isStreaming, throttle != isThrottled else { return }
        guard let config = streamConfiguration, let stream else { return }
        isThrottled = throttle
        config.minimumFrameInterval = CMTime(value: 1, timescale: ScreenWatchRules.frameRate(panelVisible: visible))
        // A refused update leaves the stream at its last rate; that is not worth a banner.
        stream.updateConfiguration(config) { _ in }
    }

    func stopWatching() {
        if let s = stream {
            s.stopCapture { _ in }
            stream = nil
        }
        streamConfiguration = nil
        isThrottled = false
        if Thread.isMainThread {
            isStreaming = false
            isFrozen = false
            activeTarget = nil
            currentFrame = nil
            isDispatched = false
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.isStreaming = false
                self?.isFrozen = false
                self?.activeTarget = nil
                self?.currentFrame = nil
                self?.isDispatched = false
            }
        }
    }

    func toggleFreeze() {
        guard isStreaming else { return }
        isFrozen.toggle()
    }

    func focusActiveWindow() {
        guard let target = activeTarget else { return }
        if !target.appBundleID.isEmpty,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: target.appBundleID).first {
            running.activate()
        }
    }

    func captureSnapshot(completion: @escaping (URL?) -> Void) {
        guard let frame = currentFrame,
              let cgImage = frame.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion(nil)
            return
        }
        shutterFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.shutterFlash = false
        }
        let appStem = (activeTarget?.appName ?? "Window")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        captureQueue.async {
            let rep = NSBitmapImageRep(cgImage: cgImage)
            guard let pngData = rep.representation(using: .png, properties: [:]) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IslandWatch", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileURL = folder.appendingPathComponent("\(appStem)-\(formatter.string(from: Date())).png")
            try? pngData.write(to: fileURL, options: .atomic)
            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([image])
                completion(fileURL)
            }
        }
    }

    func extractTextFromLiveFrame(onText: ((String) -> Void)? = nil, completion: @escaping (String) -> Void) {
        guard let frame = currentFrame,
              let cgImage = frame.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion("Window frame not ready")
            return
        }
        ImageActions.extractTextToClipboard(from: cgImage, onText: onText, completion: completion)
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              !isFrozen,
              let pixelBuffer = sampleBuffer.imageBuffer,
              !isDispatched else { return }

        isDispatched = true
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        if let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) {
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isStreaming else { return }
                if !self.isFrozen {
                    self.currentFrame = image
                }
                self.isDispatched = false
            }
        } else {
            isDispatched = false
        }
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = error.localizedDescription
            self?.stopWatching()
        }
    }
}

// MARK: - Watch Views

struct WatchPIPView: View {
    @ObservedObject var watcher: ScreenWatchManager
    let tint: Color
    var onSnapshot: ((URL) -> Void)? = nil
    var onOCR: (() -> Void)? = nil

    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 5) {
            if !watcher.hasPermission {
                permissionPrompt
            } else if watcher.isStreaming, let target = watcher.activeTarget {
                activeWatchView(target: target)
            } else {
                windowPickerView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if !watcher.isStreaming {
                watcher.refreshWindows()
            }
        }
    }

    private var permissionPrompt: some View {
        VStack(spacing: 6) {
            Image(systemName: "macwindow.on.rectangle")
                .font(.system(size: 18))
                .foregroundStyle(tint)
            Text("Watch any window live in the notch.")
                .font(.system(size: 11, weight: .semibold))
            Text("Allow Island in System Settings → Privacy & Security → Screen & System Audio Recording.")
                .font(.system(size: 8.5))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            HStack(spacing: 8) {
                Button("Open System Settings") {
                    watcher.requestPermission()
                }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(tint, in: RoundedRectangle(cornerRadius: 6))

                Button("Try Again") {
                    watcher.refreshWindows()
                }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func activeWatchView(target: WatchWindowInfo) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.black.opacity(0.45))
                if let frame = watcher.currentFrame {
                    Image(nsImage: frame)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 138, height: 78)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(watcher.shutterFlash ? 0.72 : 0))
                    .animation(.easeOut(duration: 0.16), value: watcher.shutterFlash)
            )
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(watcher.isFrozen ? Color.orange.opacity(0.6) : Color.white.opacity(0.12), lineWidth: 1))
            .onTapGesture {
                watcher.focusActiveWindow()
            }
            .help("Click to focus \(target.appName)")

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 5) {
                    if let icon = target.appIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 13, height: 13)
                    }
                    Text(target.name)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }

                HStack(spacing: 4) {
                    Circle().fill(watcher.isFrozen ? Color.orange : Color.red).frame(width: 4.5, height: 4.5)
                    Text(watcher.isFrozen ? "FROZEN" : "LIVE PIP")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(watcher.isFrozen ? .orange : .red)
                    Text("· \(target.appName)")
                        .font(.system(size: 8))
                        .foregroundStyle(.gray)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Button {
                        watcher.captureSnapshot { fileURL in
                            if let fileURL { onSnapshot?(fileURL) }
                        }
                    } label: {
                        Label("Snap", systemImage: "camera.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3)
                            .background(tint, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Copy window frame to Clipboard & add to Shelf")

                    if let onOCR {
                        Button(action: onOCR) {
                            Label("OCR", systemImage: "text.viewfinder")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("Extract text from live window frame to Clipboard")
                    }

                    Button {
                        watcher.toggleFreeze()
                    } label: {
                        Image(systemName: watcher.isFrozen ? "play.fill" : "pause.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(watcher.isFrozen ? .orange : .white.opacity(0.85))
                            .frame(width: 21, height: 20)
                            .background(watcher.isFrozen ? Color.orange.opacity(0.16) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help(watcher.isFrozen ? "Resume live stream" : "Freeze current frame")

                    Button {
                        watcher.focusActiveWindow()
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(tint)
                            .frame(width: 21, height: 20)
                            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Activate \(target.appName)")

                    Button {
                        watcher.stopWatching()
                        watcher.refreshWindows()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.gray)
                            .frame(width: 21, height: 20)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Stop watching window")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var filteredWindows: [WatchWindowInfo] {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return watcher.availableWindows
        }
        let q = searchText.lowercased()
        return watcher.availableWindows.filter {
            $0.name.lowercased().contains(q) || $0.appName.lowercased().contains(q)
        }
    }

    private var windowPickerView: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.gray)
                TextField("Filter open windows…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 9.5))
                if watcher.isLoadingWindows {
                    ProgressView().controlSize(.mini).scaleEffect(0.7)
                } else {
                    Button {
                        watcher.refreshWindows()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.gray)
                    }
                    .buttonStyle(.plain)
                    .help("Refresh open windows")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))

            if filteredWindows.isEmpty && !watcher.isLoadingWindows {
                VStack(spacing: 4) {
                    Spacer(minLength: 0)
                    Text("No open application windows found.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.gray)
                    Button("Refresh List") {
                        watcher.refreshWindows()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(tint)
                    Spacer(minLength: 0)
                }
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredWindows) { win in
                            Button {
                                watcher.startWatching(target: win)
                            } label: {
                                HStack(spacing: 6) {
                                    if let icon = win.appIcon {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .frame(width: 13, height: 13)
                                    } else {
                                        Image(systemName: "macwindow")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.gray)
                                    }
                                    Text(win.name)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if win.name != win.appName {
                                        Text("· \(win.appName)")
                                            .font(.system(size: 8.5))
                                            .foregroundStyle(.gray)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    HStack(spacing: 3) {
                                        Image(systemName: "eye.fill")
                                            .font(.system(size: 8))
                                        Text("Watch")
                                            .font(.system(size: 8.5, weight: .semibold))
                                    }
                                    .foregroundStyle(tint)
                                }
                                .padding(.horizontal, 6)
                                .frame(height: 19)
                                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Watch \(win.name) live in Island")
                        }
                    }
                }
            }
        }
    }
}

struct WatchPeekView: View {
    @ObservedObject var watcher: ScreenWatchManager
    let tint: Color
    var onSnapshot: (() -> Void)? = nil
    var onOCR: (() -> Void)? = nil
    var onExpand: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Button {
                onExpand?()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9)
                            .fill(Color.black.opacity(0.5))
                        if let frame = watcher.currentFrame {
                            Image(nsImage: frame)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .frame(width: 82, height: 46)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(Color.white.opacity(watcher.shutterFlash ? 0.72 : 0))
                            .animation(.easeOut(duration: 0.16), value: watcher.shutterFlash)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(watcher.isFrozen ? Color.orange.opacity(0.6) : Color.white.opacity(0.12), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            if let icon = watcher.activeTarget?.appIcon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 11, height: 11)
                            }
                            Text(watcher.activeTarget?.name ?? "Watching Window")
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(watcher.isFrozen ? Color.orange : Color.red).frame(width: 4, height: 4)
                            Text(watcher.isFrozen ? "FROZEN" : "LIVE PIP")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(watcher.isFrozen ? .orange : .red)
                            if let app = watcher.activeTarget?.appName, !app.isEmpty {
                                Text("· \(app)")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.gray)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Watch PIP panel")

            HStack(spacing: 5) {
                if let onSnapshot {
                    Button(action: onSnapshot) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(tint)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help("Snapshot window to Clipboard & Shelf")
                }

                if let onOCR {
                    Button(action: onOCR) {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help("Extract text from window (OCR)")
                }

                Button {
                    watcher.focusActiveWindow()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 11))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Focus window")

                Button {
                    watcher.stopWatching()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.gray)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Stop watching")
            }
        }
        .frame(height: 46)
    }
}

struct ScreenHubView: View {
    @ObservedObject var model: IslandState
    let tint: Color

    @State private var mode: ScreenMode = .screenshots

    enum ScreenMode {
        case screenshots
        case watch
        case mirror
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Button {
                    mode = .screenshots
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text("Screenshots")
                            .font(.system(size: 9, weight: mode == .screenshots ? .semibold : .regular))
                        if model.screenshots.todayCount > 0 {
                            Text("(\(model.screenshots.todayCount))")
                                .font(.system(size: 8, weight: .bold))
                        }
                    }
                    .foregroundStyle(mode == .screenshots ? tint : .gray)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(mode == .screenshots ? tint.opacity(0.16) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 4))
                    .contentShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)

                Button {
                    mode = .watch
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "macwindow.on.rectangle")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text("Watch PIP")
                            .font(.system(size: 9, weight: mode == .watch ? .semibold : .regular))
                        if model.screenWatcher.isStreaming {
                            Circle().fill(Color.red).frame(width: 4.5, height: 4.5)
                        }
                    }
                    .foregroundStyle(mode == .watch ? tint : .gray)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(mode == .watch ? tint.opacity(0.16) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 4))
                    .contentShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)

                Button {
                    mode = .mirror
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "web.camera")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text("Mirror")
                            .font(.system(size: 9, weight: mode == .mirror ? .semibold : .regular))
                        if model.cameraMirror.isRunning {
                            Circle().fill(Color.green).frame(width: 4.5, height: 4.5)
                        }
                    }
                    .foregroundStyle(mode == .mirror ? tint : .gray)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(mode == .mirror ? tint.opacity(0.16) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 4))
                    .contentShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)

                Spacer()

                if mode == .screenshots && model.screenshots.access == .ready {
                    Button { model.screenshots.reveal() } label: {
                        Image(systemName: "folder").font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(.plain).foregroundStyle(.gray)
                    .help("Show screenshots in Finder")
                } else if mode == .watch && model.screenWatcher.isStreaming {
                    Button {
                        model.screenWatcher.stopWatching()
                        model.screenWatcher.refreshWindows()
                        model.feedback(.control)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 8, weight: .semibold))
                            Text("Change Window")
                                .font(.system(size: 8.5, weight: .medium))
                        }
                        .foregroundStyle(.gray)
                    }
                    .buttonStyle(.plain)
                    .help("Switch watched window")
                }
            }
            .frame(height: 18)

            Group {
                switch mode {
                case .screenshots:
                    ScreenshotsTabView(store: model.screenshots,
                                       tint: tint,
                                       showHeader: false,
                                       inShelfCheck: { model.files.contains($0) },
                                       onPreview: { model.onPreviewImage?($0) },
                                       onOCR: { url in
                                           ImageActions.extractTextToClipboard(from: url, onText: { text in
                                               if model.clipboard.recording { model.clipboard.record(text) }
                                           }) { msg in
                                               model.feedback(.control)
                                               model.showGestureHint(msg)
                                           }
                                       },
                                       onAddToShelf: { url in
                                           model.addFiles([url])
                                           model.feedback(.control)
                                           model.showGestureHint("Added \(url.lastPathComponent) to Shelf")
                                       },
                                       onAirDrop: { url in
                                           model.airDropFiles([url])
                                       },
                                       onTrash: { item in
                                           if model.screenshots.trash(item) {
                                               model.removeFile(item.url)
                                               model.feedback(.control)
                                               model.showGestureHint("Moved \(item.id) to Trash")
                                           }
                                       })
                case .watch:
                    WatchPIPView(
                        watcher: model.screenWatcher,
                        tint: tint,
                        onSnapshot: { fileURL in
                            model.addFiles([fileURL])
                            model.feedback(.control)
                            model.showGestureHint("Copied window snapshot & added to Shelf")
                        },
                        onOCR: {
                            model.screenWatcher.extractTextFromLiveFrame(onText: { text in
                                if model.clipboard.recording { model.clipboard.record(text) }
                            }) { msg in
                                model.feedback(.control)
                                model.showGestureHint(msg)
                            }
                        }
                    )
                case .mirror:
                    CameraMirrorView(model: model, manager: model.cameraMirror, tint: tint)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            if model.cameraMirror.isRunning {
                mode = .mirror
            } else if model.screenWatcher.isStreaming {
                mode = .watch
            }
        }
    }
}

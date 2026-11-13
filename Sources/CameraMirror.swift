import AppKit
import AVFoundation
import CoreImage
import QuartzCore
import SwiftUI
import Vision

/// On-demand Notch Camera Studio: Mirror, Live QR/Barcode Scanner, Camera OCR,
/// Snapshot to Clipboard/Shelf, and Pre-Meeting Lighting/Framing/Mic Check.
final class CameraMirrorManager: NSObject, ObservableObject, AVCaptureAudioDataOutputSampleBufferDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var isRunning = false
    @Published var isMirrored = true
    @Published var micEnabled = true
    @Published var micLevel: Double = 0
    @Published var cameraName: String = ""
    @Published var errorMessage: String = ""

    // Smart Vision & Studio state
    @Published var detectedBarcode: String? = nil
    @Published var lightingStatus: String = "Checking…"
    @Published var framingStatus: String = "Looking…"
    @Published var lightingGood: Bool = true
    @Published var framingGood: Bool = false
    @Published var shutterFlash: Bool = false
    @Published var zoomFactor: CGFloat = 1.0

    func cycleZoom() {
        if zoomFactor < 1.3 {
            zoomFactor = 1.6
        } else if zoomFactor < 2.1 {
            zoomFactor = 2.5
        } else {
            zoomFactor = 1.0
        }
    }

    var zoomLabel: String {
        if zoomFactor < 1.3 { return "1×" }
        if zoomFactor < 2.1 { return "1.6×" }
        return "2.5×"
    }

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "island.camera.mirror", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "island.camera.mic", qos: .userInteractive)
    private let videoQueue = DispatchQueue(label: "island.camera.vision", qos: .userInitiated)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var videoInput: AVCaptureDeviceInput?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var audioInput: AVCaptureDeviceInput?
    private var audioOutput: AVCaptureAudioDataOutput?

    private let frameLock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?
    private var lastVisionRun: TimeInterval = 0

    func start() {
        guard !isRunning else { return }
        errorMessage = ""
        let videoStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch videoStatus {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureAndStart()
                    } else {
                        self?.errorMessage = "Camera access denied in System Settings."
                    }
                }
            }
        case .denied, .restricted:
            errorMessage = "Allow Camera access in System Settings → Privacy & Security."
        @unknown default:
            break
        }
    }

    func stop() {
        guard isRunning || session.isRunning else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            self.session.beginConfiguration()
            if let videoInput = self.videoInput {
                self.session.removeInput(videoInput)
                self.videoInput = nil
            }
            if let videoOutput = self.videoOutput {
                self.session.removeOutput(videoOutput)
                self.videoOutput = nil
            }
            if let audioInput = self.audioInput {
                self.session.removeInput(audioInput)
                self.audioInput = nil
            }
            if let audioOutput = self.audioOutput {
                self.session.removeOutput(audioOutput)
                self.audioOutput = nil
            }
            self.session.commitConfiguration()
            self.frameLock.lock()
            self.latestPixelBuffer = nil
            self.frameLock.unlock()
            DispatchQueue.main.async {
                self.isRunning = false
                self.micLevel = 0
                self.zoomFactor = 1.0
            }
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            if let videoInput = self.videoInput {
                self.session.removeInput(videoInput)
                self.videoInput = nil
            }
            if let videoOutput = self.videoOutput {
                self.session.removeOutput(videoOutput)
                self.videoOutput = nil
            }

            guard let camera = AVCaptureDevice.default(for: .video) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async {
                    self.errorMessage = "No camera found on this Mac."
                    self.isRunning = false
                }
                return
            }

            do {
                let vInput = try AVCaptureDeviceInput(device: camera)
                if self.session.canAddInput(vInput) {
                    self.session.addInput(vInput)
                    self.videoInput = vInput
                }
            } catch {
                self.session.commitConfiguration()
                DispatchQueue.main.async {
                    self.errorMessage = "Could not open camera."
                    self.isRunning = false
                }
                return
            }

            let vOut = AVCaptureVideoDataOutput()
            vOut.alwaysDiscardsLateVideoFrames = true
            vOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            vOut.setSampleBufferDelegate(self, queue: self.videoQueue)
            if self.session.canAddOutput(vOut) {
                self.session.addOutput(vOut)
                self.videoOutput = vOut
            }

            if self.micEnabled {
                let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
                if micStatus == .authorized {
                    self.attachMicInput()
                } else if micStatus == .notDetermined {
                    AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                        guard let self, granted else { return }
                        self.sessionQueue.async {
                            self.session.beginConfiguration()
                            self.attachMicInput()
                            self.session.commitConfiguration()
                        }
                    }
                }
            }

            self.session.commitConfiguration()
            self.session.startRunning()
            let camTitle = camera.localizedName
            DispatchQueue.main.async {
                self.cameraName = camTitle
                self.isRunning = true
            }
        }
    }

    private func attachMicInput() {
        guard audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
              let aInput = try? AVCaptureDeviceInput(device: mic),
              session.canAddInput(aInput) else { return }
        session.addInput(aInput)
        audioInput = aInput

        let out = AVCaptureAudioDataOutput()
        out.setSampleBufferDelegate(self, queue: audioQueue)
        if session.canAddOutput(out) {
            session.addOutput(out)
            audioOutput = out
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            guard let channel = connection.audioChannels.first else { return }
            let db = Double(channel.averagePowerLevel)
            let normalized = min(1.0, max(0.0, (db + 52.0) / 50.0))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isRunning else { return }
                self.micLevel = self.micLevel * 0.4 + normalized * 0.6
            }
            return
        }

        guard output === videoOutput,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        frameLock.lock()
        latestPixelBuffer = pixelBuffer
        frameLock.unlock()

        let now = CACurrentMediaTime()
        guard now - lastVisionRun >= 0.40 else { return }
        lastVisionRun = now

        analyzeFrame(pixelBuffer)
    }

    private func analyzeFrame(_ pixelBuffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        var lumaSum: Double = 0
        var sampleCount: Double = 0
        if let base = CVPixelBufferGetBaseAddress(pixelBuffer), width > 16, height > 16 {
            let ptr = base.assumingMemoryBound(to: UInt8.self)
            let stepX = max(8, width / 16)
            let stepY = max(8, height / 16)
            for y in stride(from: height / 6, to: height * 5 / 6, by: stepY) {
                let row = ptr + y * bytesPerRow
                for x in stride(from: width / 6, to: width * 5 / 6, by: stepX) {
                    let b = Double(row[x * 4])
                    let g = Double(row[x * 4 + 1])
                    let r = Double(row[x * 4 + 2])
                    lumaSum += (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
                    sampleCount += 1
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
        let avgLuma = sampleCount > 0 ? lumaSum / sampleCount : 0.5

        let barcodeReq = VNDetectBarcodesRequest()
        let faceReq = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([barcodeReq, faceReq])

        let foundPayload = (barcodeReq.results ?? []).compactMap { $0.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        let faces = faceReq.results ?? []

        let (lightLabel, lightOK): (String, Bool) = {
            if avgLuma < 0.20 { return ("Low Light", false) }
            if avgLuma > 0.88 { return ("Bright", false) }
            return ("Good Light", true)
        }()

        let (frameLabel, frameOK): (String, Bool) = {
            guard let face = faces.first else { return ("No Face", false) }
            let box = face.boundingBox
            let midX = box.midX
            let midY = box.midY
            if midX >= 0.30 && midX <= 0.70 && midY >= 0.22 && midY <= 0.78 && box.width >= 0.12 {
                return ("Centered", true)
            }
            return ("Off-Center", false)
        }()

        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning else { return }
            if let foundPayload {
                self.detectedBarcode = foundPayload
            }
            self.lightingStatus = lightLabel
            self.lightingGood = lightOK
            self.framingStatus = frameLabel
            self.framingGood = frameOK
        }
    }

    private func currentCGImage(mirrored: Bool) -> CGImage? {
        frameLock.lock()
        guard let pb = latestPixelBuffer else {
            frameLock.unlock()
            return nil
        }
        var ciImage = CIImage(cvPixelBuffer: pb)
        frameLock.unlock()
        if mirrored {
            ciImage = ciImage.oriented(.upMirrored)
        }
        let extent = ciImage.extent
        if zoomFactor > 1.05, extent.width > 16, extent.height > 16 {
            let cropW = extent.width / zoomFactor
            let cropH = extent.height / zoomFactor
            let cropX = max(extent.minX, min(extent.maxX - cropW, extent.midX - cropW / 2))
            let cropY = max(extent.minY, min(extent.maxY - cropH, extent.midY - cropH / 2))
            ciImage = ciImage.cropped(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH))
        }
        return ciContext.createCGImage(ciImage, from: ciImage.extent)
    }

    func captureSnapshot(completion: @escaping (URL?) -> Void) {
        DispatchQueue.main.async {
            self.shutterFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                self.shutterFlash = false
            }
        }
        videoQueue.async { [weak self] in
            guard let self, let cgImage = self.currentCGImage(mirrored: self.isMirrored) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let rep = NSBitmapImageRep(cgImage: cgImage)
            guard let pngData = rep.representation(using: .png, properties: [:]) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IslandCamera", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileURL = folder.appendingPathComponent("Camera-\(formatter.string(from: Date())).png")
            try? pngData.write(to: fileURL, options: .atomic)

            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([image])
                completion(fileURL)
            }
        }
    }

    func extractTextFromLiveFrame(completion: @escaping (String) -> Void) {
        videoQueue.async { [weak self] in
            guard let self, let cgImage = self.currentCGImage(mirrored: false) else {
                DispatchQueue.main.async { completion("Camera frame not ready") }
                return
            }
            let request = VNRecognizeTextRequest { req, _ in
                let lines = (req.results as? [VNRecognizedTextObservation])?.compactMap {
                    $0.topCandidates(1).first?.string
                } ?? []
                let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async {
                    guard !text.isEmpty else {
                        completion("No text found in camera frame")
                        return
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    completion("Copied \(lines.count) line\(lines.count == 1 ? "" : "s") from camera")
                }
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                DispatchQueue.main.async { completion("OCR failed") }
            }
        }
    }
}

/// Clips the `AVCaptureVideoPreviewLayer` strictly inside its own layer bounds and applies zoom via
/// `CATransform3DMakeScale` so zooming never overflows the NSView or blocks adjacent SwiftUI buttons.
final class CameraPreviewContainerView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()
    var zoomFactor: CGFloat = 1.0 {
        didSet { updateLayerTransform() }
    }
    var mirrored: Bool = true {
        didSet { updateMirroring() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 9
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Let SwiftUI handle all taps/buttons cleanly.
        nil
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        updateLayerTransform()
        updateMirroring()
        CATransaction.commit()
    }

    private func updateLayerTransform() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        previewLayer.transform = CATransform3DMakeScale(zoomFactor, zoomFactor, 1.0)
        CATransaction.commit()
    }

    func updateMirroring() {
        if let conn = previewLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = mirrored
        }
    }
}

struct CameraPreviewRepresentable: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool
    let zoomFactor: CGFloat

    func makeNSView(context: Context) -> CameraPreviewContainerView {
        let view = CameraPreviewContainerView()
        view.previewLayer.session = session
        view.mirrored = mirrored
        view.zoomFactor = zoomFactor
        return view
    }

    func updateNSView(_ nsView: CameraPreviewContainerView, context: Context) {
        if nsView.previewLayer.session !== session {
            nsView.previewLayer.session = session
        }
        if nsView.mirrored != mirrored {
            nsView.mirrored = mirrored
        }
        if abs(nsView.zoomFactor - zoomFactor) > 0.01 {
            nsView.zoomFactor = zoomFactor
        }
        nsView.updateMirroring()
    }
}

struct CameraMirrorView: View {
    @ObservedObject var model: IslandState
    @ObservedObject var manager: CameraMirrorManager
    let tint: Color

    private var upcomingMeetingURL: URL? {
        guard let event = model.peekEvent,
              CalendarPlanner.isJoinable(event, now: Date()) else { return nil }
        return CalendarPlanner.meetingURL(for: event)
    }

    var body: some View {
        Group {
            if manager.isRunning {
                runningView
            } else {
                idleView
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 82)
        .onDisappear {
            manager.stop()
        }
    }

    private var idleView: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(tint.opacity(0.12))
                Image(systemName: "web.camera")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(tint)
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 3) {
                Text("Notch Camera · QR Scanner · Live OCR")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(manager.errorMessage.isEmpty
                     ? "Check framing & mic, scan QR codes, OCR printed text, or snap to Shelf."
                     : manager.errorMessage)
                    .font(.system(size: 8.5))
                    .foregroundStyle(manager.errorMessage.isEmpty ? .gray : .orange)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                manager.start()
                model.feedback(.control)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("Start Camera")
                        .font(.system(size: 9.5, weight: .semibold))
                        .fixedSize()
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(tint, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .frame(height: 82)
    }

    private var runningView: some View {
        let isZoomed = manager.zoomFactor > 1.05
        let previewWidth: CGFloat = isZoomed ? 210 : 154
        return HStack(spacing: 9) {
            Button {
                manager.cycleZoom()
                model.feedback(.control)
            } label: {
                ZStack(alignment: .bottomLeading) {
                    CameraPreviewRepresentable(
                        session: manager.session,
                        mirrored: manager.isMirrored,
                        zoomFactor: manager.zoomFactor
                    )
                    .frame(width: previewWidth, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(Color.white.opacity(manager.shutterFlash ? 0.75 : 0))
                            .animation(.easeOut(duration: 0.16), value: manager.shutterFlash)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(isZoomed ? tint.opacity(0.65) : (manager.framingGood && manager.lightingGood ? Color.green.opacity(0.55) : Color.white.opacity(0.14)), lineWidth: 1)
                    )

                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            statusPill(
                                icon: manager.lightingGood ? "sun.max.fill" : "sun.min",
                                text: manager.lightingStatus,
                                ok: manager.lightingGood
                            )
                            statusPill(
                                icon: "person.crop.rectangle",
                                text: manager.framingStatus,
                                ok: manager.framingGood
                            )
                            Spacer(minLength: 0)
                            HStack(spacing: 2) {
                                Image(systemName: "plus.magnifyingglass")
                                    .font(.system(size: 6.5, weight: .bold))
                                Text(manager.zoomLabel)
                                    .font(.system(size: 7.5, weight: .bold)).monospacedDigit()
                            }
                            .foregroundStyle(isZoomed ? .black : .white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(isZoomed ? tint : Color.black.opacity(0.68), in: Capsule())
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            Circle().fill(Color.green).frame(width: 4.5, height: 4.5)
                            Text("Click video to zoom (\(manager.zoomLabel))")
                                .font(.system(size: 7, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.black.opacity(0.65), in: Capsule())
                    }
                    .padding(5)
                    .frame(width: previewWidth, height: 80)
                }
                .frame(width: previewWidth, height: 80)
                .contentShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .help("Click video to zoom in closer (1× → 1.6× → 2.5×)")

            VStack(alignment: .leading, spacing: 5) {
                if let barcode = manager.detectedBarcode {
                    HStack(spacing: 5) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(tint)
                        Text(barcode)
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 2)
                        if let url = URL(string: barcode), let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") {
                            Button("Open") {
                                NSWorkspace.shared.open(url)
                                model.feedback(.control)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(tint)
                        }
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(barcode, forType: .string)
                            model.showGestureHint("Copied QR / barcode")
                            model.feedback(.control)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        Button {
                            manager.detectedBarcode = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(.gray)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: manager.micLevel > 0.05 ? "mic.fill" : "mic")
                            .font(.system(size: 8))
                            .foregroundStyle(manager.micLevel > 0.05 ? tint : .gray)
                        Text("Mic")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.gray)
                            .fixedSize()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.10))
                                Capsule().fill(manager.micLevel > 0.85 ? Color.orange : tint)
                                    .frame(width: max(4, geo.size.width * manager.micLevel))
                                    .animation(.easeOut(duration: 0.08), value: manager.micLevel)
                            }
                        }
                        .frame(height: 5)
                        Text("QR Auto-Scan")
                            .font(.system(size: 7, weight: .medium))
                            .foregroundStyle(.gray.opacity(0.8))
                            .fixedSize()
                    }
                    .frame(height: 20)
                }

                HStack(spacing: 5) {
                    actionButton(icon: "camera.fill", title: "Snap", primary: true) {
                        manager.captureSnapshot { fileURL in
                            if let fileURL {
                                model.addFiles([fileURL])
                                model.showGestureHint("Copied photo & added to Shelf")
                            } else {
                                model.showGestureHint("Could not capture frame")
                            }
                            model.feedback(.control)
                        }
                    }

                    actionButton(icon: "text.viewfinder", title: "OCR Text", primary: false) {
                        manager.extractTextFromLiveFrame { msg in
                            model.showGestureHint(msg)
                            model.feedback(.control)
                        }
                    }
                }

                HStack(spacing: 5) {
                    actionButton(
                        icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                        title: manager.isMirrored ? "Flip" : "Mirror",
                        primary: false
                    ) {
                        manager.isMirrored.toggle()
                        model.feedback(.control)
                    }

                    if let meetURL = upcomingMeetingURL {
                        Button {
                            manager.stop()
                            model.openMeeting(meetURL)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "video.fill")
                                    .font(.system(size: 8))
                                Text("Join")
                                    .font(.system(size: 8, weight: .semibold))
                                    .fixedSize()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(Color.green.opacity(0.28), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        manager.stop()
                        model.feedback(.control)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "xmark")
                                .font(.system(size: 7.5, weight: .bold))
                            Text("Off")
                                .font(.system(size: 8, weight: .semibold))
                                .fixedSize()
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 82)
    }

    private func statusPill(icon: String, text: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 6.5, weight: .bold))
                .foregroundStyle(ok ? Color.green : Color.orange)
            Text(text)
                .font(.system(size: 6.5, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
        }
        .padding(.horizontal, 4.5)
        .padding(.vertical, 1.5)
        .background(Color.black.opacity(0.68), in: Capsule())
    }

    private func actionButton(icon: String, title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 8, weight: .semibold))
                Text(title)
                    .font(.system(size: 8, weight: .semibold))
                    .fixedSize()
            }
            .foregroundStyle(primary ? .black : .white)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .background(primary ? tint : Color.white.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

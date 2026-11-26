import AppKit
import Vision
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Local, 100% offline Vision OCR, PDF merging, and quick image transformations (PNG conversion, 50% downscale).
enum ImageActions {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "webp", "tiff", "bmp", "gif"]

    static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    static func isPDFOrImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "pdf" || imageExtensions.contains(ext)
    }

    /// Combines one or more image and/or PDF files into a single PDF document.
    static func mergeToPDF(_ urls: [URL]) -> URL? {
        let valid = urls.filter { isPDFOrImage($0) && FileManager.default.fileExists(atPath: $0.path) }
        guard let first = valid.first else { return nil }
        let merged = PDFDocument()
        var pageIndex = 0
        for url in valid {
            if url.pathExtension.lowercased() == "pdf", let srcDoc = PDFDocument(url: url) {
                for i in 0..<srcDoc.pageCount {
                    if let page = srcDoc.page(at: i) {
                        merged.insert(page, at: pageIndex)
                        pageIndex += 1
                    }
                }
            } else if let image = NSImage(contentsOf: url), let page = PDFPage(image: image) {
                merged.insert(page, at: pageIndex)
                pageIndex += 1
            }
        }
        guard pageIndex > 0 else { return nil }
        let folder = first.deletingLastPathComponent()
        let baseStem = valid.count == 1
            ? first.deletingPathExtension().lastPathComponent
            : "\(first.deletingPathExtension().lastPathComponent)-Merged"
        var candidate = folder.appendingPathComponent("\(baseStem).pdf")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(baseStem) \(counter).pdf")
            counter += 1
        }
        if merged.write(to: candidate) {
            return candidate
        }
        // Fallback to temporary directory if the source folder is read-only
        let tempCandidate = FileManager.default.temporaryDirectory.appendingPathComponent(candidate.lastPathComponent)
        try? FileManager.default.removeItem(at: tempCandidate)
        return merged.write(to: tempCandidate) ? tempCandidate : nil
    }

    /// Runs macOS Vision `VNRecognizeTextRequest` on an image URL and copies recognized text to the pasteboard.
    static func extractTextToClipboard(from url: URL,
                                       onText: ((String) -> Void)? = nil,
                                       completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(url: url, options: [:])
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do {
                try handler.perform([request])
                let lines = (request.results ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let joined = lines.joined(separator: "\n")
                let wordCount = joined.split(whereSeparator: \.isWhitespace).count
                DispatchQueue.main.async {
                    if joined.isEmpty {
                        completion("No text found in image")
                    } else {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(joined, forType: .string)
                        onText?(joined)
                        if wordCount > 0 {
                            completion("Copied \(wordCount) \(wordCount == 1 ? "word" : "words") (OCR)")
                        } else {
                            completion("Copied \(lines.count) \(lines.count == 1 ? "line" : "lines") (OCR)")
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    completion("OCR failed for \(url.lastPathComponent)")
                }
            }
        }
    }

    /// Runs macOS Vision `VNRecognizeTextRequest` on a `CGImage` and copies recognized text to the pasteboard.
    static func extractTextToClipboard(from cgImage: CGImage,
                                       onText: ((String) -> Void)? = nil,
                                       completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do {
                try handler.perform([request])
                let lines = (request.results ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let joined = lines.joined(separator: "\n")
                let wordCount = joined.split(whereSeparator: \.isWhitespace).count
                DispatchQueue.main.async {
                    if joined.isEmpty {
                        completion("No text found in frame")
                    } else {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(joined, forType: .string)
                        onText?(joined)
                        if wordCount > 0 {
                            completion("Copied \(wordCount) \(wordCount == 1 ? "word" : "words") (OCR)")
                        } else {
                            completion("Copied \(lines.count) \(lines.count == 1 ? "line" : "lines") (OCR)")
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    completion("OCR failed")
                }
            }
        }
    }

    /// Converts an image file to PNG alongside the original file and returns the new URL.
    static func convertToPNG(_ url: URL) -> URL? {
        guard let image = NSImage(contentsOf: url),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            return nil
        }
        let folder = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent("\(stem).png")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) && candidate != url {
            candidate = folder.appendingPathComponent("\(stem) \(counter).png")
            counter += 1
        }
        do {
            try pngData.write(to: candidate, options: .atomic)
            return candidate
        } catch {
            return nil
        }
    }

    /// Scales an image file to 50% dimensions and writes `<name> @0.5x.png` alongside it.
    static func resizeHalf(_ url: URL) -> URL? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let newW = max(1, cgImage.width / 2)
        let newH = max(1, cgImage.height / 2)
        guard let colorSpace = cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil,
                                  width: newW,
                                  height: newH,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        guard let scaled = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: scaled)
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return nil }

        let folder = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent("\(stem) 50%.png")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(stem) 50% \(counter).png")
            counter += 1
        }
        do {
            try pngData.write(to: candidate, options: .atomic)
            return candidate
        } catch {
            return nil
        }
    }
}

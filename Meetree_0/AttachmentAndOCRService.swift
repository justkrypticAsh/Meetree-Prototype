import Foundation
import PDFKit
import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import Vision
import VisionKit

// -------------------------------------------------------------
// On-Device Vision OCR & Attachment Storage Service
// -------------------------------------------------------------
enum AttachmentStorageService {
    static func saveData(_ data: Data, preferredExtension: String) throws -> String {
        let fileName = "att_\(UUID().uuidString.prefix(10)).\(preferredExtension)"
        let dest = DataProtectionService.attachmentsDirectoryURL().appendingPathComponent(fileName)
        try data.write(to: dest, options: .atomic)
        DataProtectionService.protectFile(dest, excludeFromBackup: false)
        return fileName
    }

    static func importFile(from sourceURL: URL) throws -> String {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }
        let ext = sourceURL.pathExtension.isEmpty ? "dat" : sourceURL.pathExtension
        let data = try Data(contentsOf: sourceURL)
        return try saveData(data, preferredExtension: ext)
    }

    static func extractOCRText(from fileURL: URL) async -> String {
        let ext = fileURL.pathExtension.lowercased()
        if ext == "pdf" {
            if let doc = PDFDocument(url: fileURL) {
                var textParts: [String] = []
                for idx in 0..<min(doc.pageCount, 10) {
                    if let page = doc.page(at: idx) {
                        if let pageText = page.string, !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            textParts.append(pageText)
                        } else {
                            let img = page.thumbnail(of: CGSize(width: 1400, height: 1800), for: .mediaBox)
                            if let cg = img.cgImage {
                                let ocr = await recognizeText(cgImage: cg)
                                if !ocr.isEmpty { textParts.append(ocr) }
                            }
                        }
                    }
                }
                return textParts.joined(separator: "\n")
            }
            return ""
        } else if let image = UIImage(contentsOfFile: fileURL.path), let cg = image.cgImage {
            return await recognizeText(cgImage: cg)
        } else if ["txt", "md", "csv", "json"].contains(ext),
                  let txt = try? String(contentsOf: fileURL, encoding: .utf8) {
            return String(txt.prefix(8000))
        }
        return ""
    }

    private static func recognizeText(cgImage: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, _ in
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["en-IN", "en-US", "hi-IN"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }
}

// -------------------------------------------------------------
// QuickLook Preview Wrapper
// -------------------------------------------------------------
struct QuickLookPreviewSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            url as NSURL
        }
    }
}

// -------------------------------------------------------------
// VisionKit Document Scanner Wrapper
// -------------------------------------------------------------
struct DocumentScannerSheet: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    var onScannedImages: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScannerSheet
        init(parent: DocumentScannerSheet) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var images: [UIImage] = []
            for idx in 0..<scan.pageCount {
                images.append(scan.imageOfPage(at: idx))
            }
            parent.dismiss()
            parent.onScannedImages(images)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.dismiss()
        }
    }
}

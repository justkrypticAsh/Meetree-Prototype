import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct MeetingNotesAttachmentsSection: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var meeting: Meeting

    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var showScanner = false
    @State private var showFileImporter = false
    @State private var previewURL: IdentifiableURL?
    @State private var isProcessingAttachment = false
    @State private var attachmentError: String?

    struct IdentifiableURL: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Notes")
            EaseCard {
                TextEditor(text: $meeting.typedNotes)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 90)
                    .onChange(of: meeting.typedNotes) { _, _ in
                        try? modelContext.save()
                    }
                    .accessibilityLabel("Meeting typed notes")
            }

            SectionLabel("Attachments", count: meeting.attachments.count)
            EaseCard {
                VStack(alignment: .leading, spacing: 12) {
                    if let attachmentError {
                        Text(attachmentError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if isProcessingAttachment {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Saving & running on-device OCR…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    ForEach(meeting.attachments) { att in
                        HStack(spacing: 12) {
                            Button {
                                previewURL = IdentifiableURL(url: att.fileURL)
                            } label: {
                                HStack(spacing: 12) {
                                    IconTile(iconForKind(att.kind), theme: .coral)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(att.fileName)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        if !att.extractedOCRText.isEmpty {
                                            Text("OCR: \(att.extractedOCRText)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        } else {
                                            Text(att.kind.capitalized)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "eye")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                try? FileManager.default.removeItem(at: att.fileURL)
                                modelContext.delete(att)
                                try? modelContext.save()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete attachment \(att.fileName)")
                        }
                        Divider()
                    }

                    HStack(spacing: 18) {
                        PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                            Label("Photo", systemImage: "photo")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.plain)

                        if VNDocumentCameraViewController.isSupported {
                            Button {
                                showScanner = true
                            } label: {
                                Label("Scan", systemImage: "doc.viewfinder")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            showFileImporter = true
                        } label: {
                            Label("File", systemImage: "folder")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(EaseColors.accent)
                }
            }
        }
        .onChange(of: pickedPhotoItem) { _, item in
            guard let item else { return }
            importPhoto(item)
        }
        .sheet(isPresented: $showScanner) {
            DocumentScannerSheet { images in
                saveScannedImages(images)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.pdf, .image, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importExternalFile(url)
                }
            case .failure(let err):
                attachmentError = err.localizedDescription
            }
        }
        .sheet(item: $previewURL) { item in
            QuickLookPreviewSheet(url: item.url)
        }
    }

    private func iconForKind(_ kind: String) -> String {
        switch kind {
        case "image": return "photo.fill"
        case "scan": return "doc.text.viewfinder"
        default: return "doc.fill"
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) {
        isProcessingAttachment = true
        attachmentError = nil
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw NSError(domain: "EASE.Attach", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not read selected image."])
                }
                let fileName = try AttachmentStorageService.saveData(data, preferredExtension: "jpg")
                let url = DataProtectionService.attachmentsDirectoryURL().appendingPathComponent(fileName)
                let ocr = await AttachmentStorageService.extractOCRText(from: url)
                let record = AttachmentRecord(fileName: fileName, kind: "image", extractedOCRText: ocr)
                record.meeting = meeting
                modelContext.insert(record)
                try? modelContext.save()
            } catch {
                attachmentError = error.localizedDescription
            }
            pickedPhotoItem = nil
            isProcessingAttachment = false
        }
    }

    private func saveScannedImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        isProcessingAttachment = true
        attachmentError = nil
        Task {
            for img in images {
                if let data = img.jpegData(compressionQuality: 0.85),
                   let fileName = try? AttachmentStorageService.saveData(data, preferredExtension: "jpg") {
                    let url = DataProtectionService.attachmentsDirectoryURL().appendingPathComponent(fileName)
                    let ocr = await AttachmentStorageService.extractOCRText(from: url)
                    let record = AttachmentRecord(fileName: fileName, kind: "scan", extractedOCRText: ocr)
                    record.meeting = meeting
                    modelContext.insert(record)
                }
            }
            try? modelContext.save()
            isProcessingAttachment = false
        }
    }

    private func importExternalFile(_ sourceURL: URL) {
        isProcessingAttachment = true
        attachmentError = nil
        Task {
            do {
                let fileName = try AttachmentStorageService.importFile(from: sourceURL)
                let url = DataProtectionService.attachmentsDirectoryURL().appendingPathComponent(fileName)
                let ocr = await AttachmentStorageService.extractOCRText(from: url)
                let record = AttachmentRecord(fileName: fileName, kind: "document", extractedOCRText: ocr)
                record.meeting = meeting
                modelContext.insert(record)
                try? modelContext.save()
            } catch {
                attachmentError = error.localizedDescription
            }
            isProcessingAttachment = false
        }
    }
}

#if DEBUG
#Preview("Notes & Attachments") {
    ScrollView {
        MeetingNotesAttachmentsSection(meeting: EasePreviewData.sampleMeeting)
            .padding()
    }
    .background(EaseAmbientBackground())
    .modelContainer(EasePreviewData.container)
}
#endif

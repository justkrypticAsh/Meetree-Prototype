import SwiftData
import SwiftUI

struct ShareSnapshotPayload: Codable {
    let title: String
    let summary: String
    let key_points: [String]
    let decisions: [DecisionDTO]
    let open_questions: [OpenQuestionDTO]
    let action_items: [ActionItemDTO]
}

struct ShareSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let meeting: Meeting

    @State private var pdfURL: URL?
    @State private var pdfError: String?

    @State private var expiryChoice = "7d"
    @State private var generatedShareURL: URL?
    @State private var isCreatingLink = false
    @State private var linkError: String?
    @State private var showSharedLinks = false

    var body: some View {
        NavigationStack {
            List {
                // Option 1: Send as PDF (Zero server storage)
                Section {
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label("Send as PDF", systemImage: "doc.richtext")
                                .font(.headline)
                                .foregroundStyle(EaseColors.accent)
                        }
                    } else {
                        Button {
                            generatePDF()
                        } label: {
                            Label("Prepare PDF Export", systemImage: "doc.richtext")
                                .font(.headline)
                        }
                    }
                    if let pdfError {
                        Text(pdfError).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("Local Export")
                } footer: {
                    Text("Generates a local PDF on your iPhone. Nothing is stored on our server.")
                }

                // Option 2: Encrypted Share Link
                Section {
                    Picker("Link Expiry", selection: $expiryChoice) {
                        Text("24 hours").tag("24h")
                        Text("7 days").tag("7d")
                        Text("30 days").tag("30d")
                    }
                    .pickerStyle(.segmented)

                    Button {
                        createEncryptedLink()
                    } label: {
                        HStack {
                            Label(isCreatingLink ? "Encrypting & Creating Link…" : "Create Encrypted Share Link", systemImage: "lock.doc")
                                .font(.headline)
                            Spacer()
                            if isCreatingLink { ProgressView() }
                        }
                    }
                    .disabled(isCreatingLink)

                    if let generatedShareURL {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(generatedShareURL.absoluteString)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .foregroundStyle(.secondary)

                            HStack {
                                ShareLink(item: generatedShareURL) {
                                    Label("Share Link", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(EaseColors.accent)

                                Button("Copy") {
                                    UIPasteboard.general.url = generatedShareURL
                                    EaseHaptics.done()
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if let linkError {
                        Text(linkError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Encrypted Read-Only Link")
                } footer: {
                    Text("Encrypted on your iPhone with AES-GCM. The decryption key stays in the URL #key fragment so our server cannot read your meeting notes.")
                }

                Section {
                    Button {
                        showSharedLinks = true
                    } label: {
                        Label("Manage Shared Links", systemImage: "link")
                    }
                }
            }
            .navigationTitle("Share Meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showSharedLinks) {
                SharedLinksView()
            }
            .onAppear {
                generatePDF()
            }
        }
    }

    private func generatePDF() {
        do {
            pdfURL = try PDFExportService.renderMoMPDF(for: meeting)
            pdfError = nil
        } catch {
            pdfError = error.localizedDescription
        }
    }

    private func createEncryptedLink() {
        isCreatingLink = true
        linkError = nil
        Task {
            do {
                let snapshot = ShareSnapshotPayload(
                    title: meeting.title,
                    summary: meeting.summary,
                    key_points: meeting.keyPoints,
                    decisions: meeting.decisions,
                    open_questions: meeting.openQuestions,
                    action_items: meeting.actionItems.map {
                        ActionItemDTO(
                            text: $0.text,
                            evidence: $0.evidence,
                            time_ms: $0.timeMs,
                            status: $0.status,
                            uncertain: $0.uncertain
                        )
                    }
                )
                let enc = try ShareCryptoService.encryptJSON(snapshot)
                let asOfDate = Date()
                let resp = try await BackendClient.shared.createEncryptedShare(
                    ciphertextB64: enc.ciphertextBase64Url,
                    nonceB64: enc.nonceBase64Url,
                    expiresIn: expiryChoice,
                    asOf: asOfDate.ISO8601Format()
                )
                let base = BackendClient.shared.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let fullString = "\(base)\(resp.share_path)#key=\(enc.keyBase64Url)"
                guard let url = URL(string: fullString) else {
                    throw BackendError.invalidURL
                }
                let expDate = ISO8601DateFormatter().date(from: resp.expires_at) ?? Date().addingTimeInterval(86400 * 7)
                let record = ShareLinkRecord(
                    token: resp.token,
                    shareURLString: fullString,
                    expiresAt: expDate,
                    asOf: asOfDate
                )
                record.meeting = meeting
                modelContext.insert(record)
                try? modelContext.save()

                generatedShareURL = url
                EaseHaptics.done()
            } catch {
                linkError = error.localizedDescription
            }
            isCreatingLink = false
        }
    }
}

#if DEBUG
#Preview("Share Sheet") {
    ShareSheetView(meeting: EasePreviewData.sampleMeeting)
        .modelContainer(EasePreviewData.container)
}
#endif

#if DEBUG
import SwiftData
import SwiftUI

struct EvalExportBundle: Codable {
    let meeting_id: String
    let title: String
    let transcription_engine: String
    let segments: [TranscriptSegmentDTO]
    let summary: String
    let key_points: [String]
    let decisions: [DecisionDTO]
    let open_questions: [OpenQuestionDTO]
    let action_items: [ActionItemDTO]
    let metrics: EvalRunMetricsDTO?
}

@MainActor
enum DebugDemoDataManager {
    static func setDemoDataEnabled(_ enabled: Bool, context: ModelContext) {
        AppSettings.debugDemoDataEnabled = enabled
        let descriptor = FetchDescriptor<Meeting>()
        let all = (try? context.fetch(descriptor)) ?? []
        for m in all where m.isDemoData {
            context.delete(m)
        }
        let gDesc = FetchDescriptor<MeetingGroup>()
        let allGroups = (try? context.fetch(gDesc)) ?? []
        for g in allGroups where g.id.hasPrefix("demo_group_") {
            context.delete(g)
        }

        if enabled {
            let group = MeetingGroup(
                id: "demo_group_1",
                name: "Product Launch Sync",
                summary: "Aligned on Hinglish audio capture, offline-first SwiftData, and E2EE read-only share links.",
                decisions: ["Use Gemini for Hinglish STT and single-pass extraction"],
                openQuestions: ["Test room noise with 4 participants"],
                commitments: ["Verify Siri Start Recording on physical iPhone"],
                keyNames: ["Ashish", "Sahil", "Priya"]
            )
            context.insert(group)

            let m1 = Meeting(
                id: "demo_meet_1",
                title: "Kickoff: Hinglish Capture",
                domain: "Startup",
                createdAt: Date().addingTimeInterval(-86400 * 2),
                durationMs: 185000,
                processingStatus: "completed",
                transcriptionEngineUsed: "gemini",
                isReviewed: true,
                isDemoData: true,
                summary: "Team reviewed in-person meeting recording flow. Decided to prioritize Hinglish fidelity and local SwiftData persistence.",
                brief60_90s: "Welcome to Product Launch Sync. Last time the team confirmed Hinglish capture with Gemini and local SwiftData persistence.",
                participants: [ParticipantContact(name: "Ashish"), ParticipantContact(name: "Sahil")]
            )
            m1.group = group
            m1.keyPoints = ["Hinglish code-switching stays verbatim", "Audio stays local on phone"]
            m1.decisions = [
                DecisionDTO(text: "Keep SwiftData local on free personal team", evidence: "SwiftData local-only rakhte hain abhi", time_ms: 42000, uncertain: false)
            ]
            m1.openQuestions = [
                OpenQuestionDTO(text: "What is latency on 30-min recordings?", evidence: "30 minute clip par kitna time lagega?", time_ms: 95000, uncertain: false)
            ]
            let a1 = ActionItemRecord(text: "Record two real Hinglish test meetings", evidence: "Do real Hinglish meetings record karke test karenge", timeMs: 120000, status: "open", uncertain: false)
            a1.meeting = m1
            m1.actionItems = [a1]
            context.insert(m1)
        }
        try? context.save()
    }
}

struct DebugEvalView: View {
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    var body: some View {
        List {
            if meetings.isEmpty {
                ContentUnavailableView(
                    "No Meetings Recorded",
                    systemImage: "waveform.badge.magnifyingglass",
                    description: Text("Record a meeting to inspect tokens, latencies, cost, and compare engines.")
                )
            } else {
                ForEach(meetings) { meeting in
                    NavigationLink {
                        MeetingEvalDetailView(meeting: meeting)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(meeting.title)
                                .font(.headline)
                            HStack(spacing: 8) {
                                Text(meeting.transcriptionEngineUsed)
                                if let m = meeting.evalMetrics {
                                    Text("·")
                                    Text(m.model_name)
                                    Text("·")
                                    Text("$\(String(format: "%.4f", m.estimated_cost_usd))")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Eval Harness")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MeetingEvalDetailView: View {
    let meeting: Meeting
    @StateObject private var backend = BackendClient.shared

    @State private var rerunEngine: TranscriptionEngineChoice = .gemini
    @State private var rerunModel: String = ""
    @State private var isRerunning = false
    @State private var rerunError: String?
    @State private var comparisonResult: MeetingJobResultDTO?
    @State private var exportedURL: URL?

    var body: some View {
        List {
            if let metrics = meeting.evalMetrics {
                Section("Original Run Metrics") {
                    metricRow("Engine", meeting.transcriptionEngineUsed)
                    metricRow("Model", metrics.model_name)
                    metricRow("STT Latency", "\(metrics.stt_latency_ms) ms")
                    metricRow("Extraction Latency", "\(metrics.extraction_latency_ms) ms")
                    metricRow("Total Latency", "\(metrics.total_latency_ms) ms")
                    metricRow("Tokens (In / Out)", "\(metrics.input_tokens) / \(metrics.output_tokens)")
                    metricRow("Estimated Cost", "$\(String(format: "%.5f", metrics.estimated_cost_usd))")
                    if !metrics.validation_errors.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Validation Errors").font(.caption.bold()).foregroundStyle(.red)
                            ForEach(metrics.validation_errors, id: \.self) { err in
                                Text(err).font(.caption2).foregroundStyle(.red)
                            }
                        }
                    }
                }
            } else {
                Section("Metrics") {
                    Text("No server Eval metrics recorded for this meeting.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Raw Transcript (\(meeting.segments.count) segments)") {
                if meeting.segments.isEmpty {
                    Text("Empty transcript").foregroundStyle(.secondary)
                } else {
                    ForEach(meeting.segments) { seg in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("[\(seg.start_ms)ms] \(seg.speaker_label)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                            Text(seg.text).font(.caption)
                        }
                    }
                }
            }

            // Re-run Saved Recording & Compare Side-by-Side
            Section("Re-run & Compare") {
                Picker("Engine", selection: $rerunEngine) {
                    ForEach(TranscriptionEngineChoice.allCases) { e in
                        Text(e.displayName).tag(e)
                    }
                }

                if !backend.allowedModels.isEmpty {
                    Picker("Model (Backend Allowlist)", selection: $rerunModel) {
                        Text("Server Default").tag("")
                        ForEach(backend.allowedModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                }

                Button {
                    runComparison()
                } label: {
                    HStack {
                        Label(isRerunning ? "Re-running…" : "Re-run Saved Audio", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if isRerunning { ProgressView() }
                    }
                }
                .disabled(isRerunning || meeting.audioURL == nil)

                if let rerunError {
                    Text(rerunError).font(.caption).foregroundStyle(.red)
                }
            }

            if let comp = comparisonResult {
                Section("Side-by-Side Comparison") {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Original").font(.caption.bold()).foregroundStyle(.secondary)
                            Text("Engine: \(meeting.transcriptionEngineUsed)").font(.caption2)
                            Text("Model: \(meeting.evalMetrics?.model_name ?? "-")").font(.caption2)
                            Text("Latency: \(meeting.evalMetrics?.total_latency_ms ?? 0) ms").font(.caption2)
                            Text("Decisions: \(meeting.decisions.count)").font(.caption2)
                            Text("Actions: \(meeting.actionItems.count)").font(.caption2)
                            Text(meeting.summary).font(.caption2).lineLimit(5)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Re-run").font(.caption.bold()).foregroundStyle(EaseColors.accent)
                            Text("Engine: \(comp.transcription.engine_used)").font(.caption2)
                            Text("Model: \(comp.metrics.model_name)").font(.caption2)
                            Text("Latency: \(comp.metrics.total_latency_ms) ms").font(.caption2)
                            Text("Decisions: \(comp.extraction.decisions.count)").font(.caption2)
                            Text("Actions: \(comp.extraction.action_items.count)").font(.caption2)
                            Text(comp.extraction.summary).font(.caption2).lineLimit(5)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Re-run Transcript Preview").font(.caption.bold())
                        Text(comp.transcription.full_text.isEmpty ? "(empty)" : comp.transcription.full_text)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Export Run (Transcript + MoM JSON + Metrics, NO audio)
            Section("Export Eval Run") {
                if let exportedURL {
                    ShareLink(item: exportedURL) {
                        Label("Share Eval JSON (No Audio)", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button("Prepare Export JSON") {
                        prepareExport()
                    }
                }
            }
        }
        .navigationTitle("Eval Details")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if backend.allowedModels.isEmpty {
                _ = await backend.testConnection()
            }
            prepareExport()
        }
    }

    private func metricRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.body.monospacedDigit())
        }
    }

    private func runComparison() {
        guard let audioURL = meeting.audioURL else { return }
        isRerunning = true
        rerunError = nil
        Task {
            do {
                let resolved = await OnDeviceSpeechService.shared.resolveTranscription(
                    audioURL: audioURL,
                    engineChoice: rerunEngine,
                    languageChoice: AppSettings.speechLanguage,
                    speakerLabellingEnabled: meeting.speakerLabellingEnabled
                )
                let engineStr = resolved.engine
                let onDeviceSegs = resolved.segments

                let created = try await BackendClient.shared.submitMeetingJob(
                    audioURL: onDeviceSegs == nil ? audioURL : nil,
                    transcriptSegments: onDeviceSegs,
                    meetingTitle: meeting.title,
                    domain: meeting.domain,
                    durationMs: meeting.durationMs,
                    transcriptionEngine: engineStr,
                    speakerLabelling: meeting.speakerLabellingEnabled,
                    participantCount: max(1, meeting.participants.count),
                    groupRunningBrief: meeting.group?.toRunningBriefDTO(),
                    previousMeetingId: nil,
                    previousMeetingSummary: nil,
                    notesContext: meeting.typedNotes,
                    ocrContext: nil,
                    modelOverride: rerunModel.isEmpty ? nil : rerunModel,
                    idempotencyKey: "eval_\(meeting.id)_\(UUID().uuidString.prefix(8))"
                )

                for _ in 0..<120 {
                    let statusResp = try await BackendClient.shared.fetchJobStatus(jobId: created.job_id)
                    if statusResp.status == "completed", let result = statusResp.result {
                        comparisonResult = result
                        _ = try? await BackendClient.shared.ackJob(jobId: created.job_id)
                        isRerunning = false
                        return
                    } else if statusResp.status == "failed" {
                        throw BackendError.serverError(statusCode: 500, message: statusResp.error_message ?? "Re-run failed")
                    }
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                }
                throw BackendError.networkError("Eval re-run timed out.")
            } catch {
                rerunError = error.localizedDescription
                isRerunning = false
            }
        }
    }

    private func prepareExport() {
        let bundle = EvalExportBundle(
            meeting_id: meeting.id,
            title: meeting.title,
            transcription_engine: meeting.transcriptionEngineUsed,
            segments: meeting.segments,
            summary: meeting.summary,
            key_points: meeting.keyPoints,
            decisions: meeting.decisions,
            open_questions: meeting.openQuestions,
            action_items: meeting.actionItems.map {
                ActionItemDTO(text: $0.text, evidence: $0.evidence, time_ms: $0.timeMs, status: $0.status, uncertain: $0.uncertain)
            },
            metrics: meeting.evalMetrics
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(bundle) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("eval_\(meeting.id.prefix(8)).json")
            try? data.write(to: url, options: .atomic)
            exportedURL = url
        }
    }
}

#Preview("Eval Harness") {
    NavigationStack {
        DebugEvalView()
    }
    .modelContainer(EasePreviewData.container)
}

#Preview("Meeting Eval Detail") {
    NavigationStack {
        MeetingEvalDetailView(meeting: EasePreviewData.sampleMeeting)
    }
    .modelContainer(EasePreviewData.container)
}
#endif

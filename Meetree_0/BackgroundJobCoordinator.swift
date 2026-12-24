import Combine
import Foundation
import SwiftData
import UserNotifications

// -------------------------------------------------------------
// Background Upload & Job Polling Coordinator
// - Handles resumable URLSession background file uploads
// - Polls GET /jobs/{id} while app is active
// - Persists result into SwiftData and acks server for hard-delete
// - Fires local UserNotification on completion / review / gaps
// -------------------------------------------------------------
@MainActor
final class BackgroundJobCoordinator: NSObject, ObservableObject {
    static let shared = BackgroundJobCoordinator()

    @Published var activePollingMeetingIds: Set<String> = []
    @Published var lastNotificationStatus: String?

    private lazy var backgroundSession: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "com.ashishkumarsharma.meetree.bg.upload")
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.waitsForConnectivity = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private var activePolls: [String: Task<Void, Never>] = [:]
    private var uploadTempFiles: [Int: URL] = [:]

    private override init() {
        super.init()
    }

    func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func sendLocalNotification(title: String, body: String, identifier: String = UUID().uuidString) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let req = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
    }

    func scheduleReviewReminder(for meeting: Meeting, delayHours: TimeInterval = 4) {
        let content = UNMutableNotificationContent()
        content.title = "Review MoM: \(meeting.title)"
        content.body = "Tap to verify extracted decisions and action items before sharing."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, delayHours * 3600), repeats: false)
        let req = UNNotificationRequest(identifier: "review_\(meeting.id)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
    }

    func scheduleGapReminder(groupName: String, days: Int = 7) {
        let content = UNMutableNotificationContent()
        content.title = "Catch up on \(groupName)"
        content.body = "It's been \(days) days since your last linked meeting."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(days * 86400), repeats: false)
        let req = UNNotificationRequest(identifier: "gap_\(groupName)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
    }

    // -------------------------------------------------------------
    // Submit & Process Meeting Job
    // -------------------------------------------------------------
    func submitAndTrackMeeting(
        meeting: Meeting,
        modelContext: ModelContext,
        modelOverride: String? = nil
    ) async {
        meeting.processingStatus = "transcribing"
        meeting.processingError = nil
        try? modelContext.save()

        let resolved = await OnDeviceSpeechService.shared.resolveTranscription(
            audioURL: meeting.audioURL,
            engineChoice: AppSettings.debugTranscriptionEngine,
            languageChoice: AppSettings.speechLanguage,
            speakerLabellingEnabled: meeting.speakerLabellingEnabled
        )
        let chosenEngine = resolved.engine
        let onDeviceSegments = resolved.segments
        if resolved.durationMs > 0 {
            meeting.durationMs = resolved.durationMs
        }
        meeting.transcriptionEngineUsed = chosenEngine

        let groupBrief = meeting.group?.toRunningBriefDTO()
        let prevMeeting = meeting.group?.meetings
            .filter { $0.id != meeting.id && $0.processingStatus == "completed" }
            .sorted { $0.createdAt > $1.createdAt }
            .first

        let ocrText = meeting.attachments
            .map { $0.extractedOCRText }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")

        let isPlaceholderTitle = meeting.title == "Untitled Meeting"
            || meeting.title == "New Meeting"
            || meeting.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || meeting.title.hasPrefix("Meeting ")

        do {
            let created = try await BackendClient.shared.submitMeetingJob(
                audioURL: onDeviceSegments == nil ? meeting.audioURL : nil,
                transcriptSegments: onDeviceSegments,
                meetingTitle: isPlaceholderTitle ? nil : meeting.title,
                domain: meeting.domain,
                durationMs: meeting.durationMs,
                transcriptionEngine: chosenEngine,
                speakerLabelling: meeting.speakerLabellingEnabled,
                participantCount: max(1, meeting.participants.count),
                groupRunningBrief: groupBrief,
                previousMeetingId: prevMeeting?.id,
                previousMeetingSummary: prevMeeting?.summary,
                notesContext: meeting.typedNotes,
                ocrContext: ocrText.isEmpty ? nil : ocrText,
                modelOverride: modelOverride,
                idempotencyKey: meeting.id
            )
            meeting.jobId = created.job_id
            meeting.processingStatus = created.status
            try? modelContext.save()
            startPolling(meeting: meeting, modelContext: modelContext)
        } catch {
            meeting.processingStatus = "failed"
            meeting.processingError = error.localizedDescription
            try? modelContext.save()
        }
    }

    /// Resumes polling for any queued/processing jobs when app enters foreground
    func resumeIncompleteJobs(modelContext: ModelContext) {
        let descriptor = FetchDescriptor<Meeting>()
        guard let all = try? modelContext.fetch(descriptor) else { return }
        for meeting in all where ["queued", "transcribing", "extracting"].contains(meeting.processingStatus) {
            if meeting.jobId != nil {
                startPolling(meeting: meeting, modelContext: modelContext)
            }
        }
    }

    func startPolling(meeting: Meeting, modelContext: ModelContext) {
        guard let jobId = meeting.jobId else { return }
        activePolls[meeting.id]?.cancel()
        activePollingMeetingIds.insert(meeting.id)

        activePolls[meeting.id] = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.activePollingMeetingIds.remove(meeting.id)
                self.activePolls.removeValue(forKey: meeting.id)
            }

            var delayNs: UInt64 = 600_000_000 // 0.6s fast initial polling for ~4-5s Gemini jobs
            for attempt in 0..<240 {
                if Task.isCancelled { return }
                do {
                    let statusResp = try await BackendClient.shared.fetchJobStatus(jobId: jobId)
                    meeting.processingStatus = statusResp.status
                    if statusResp.status == "completed", let result = statusResp.result {
                        self.applyJobResult(result, to: meeting, modelContext: modelContext)
                        _ = try? await BackendClient.shared.ackJob(jobId: jobId)
                        self.sendLocalNotification(
                            title: "MoM Ready",
                            body: "\(meeting.title) is ready to review.",
                            identifier: "mom_ready_\(meeting.id)"
                        )
                        self.scheduleReviewReminder(for: meeting)
                        return
                    } else if statusResp.status == "failed" {
                        let rawErr = statusResp.error_message ?? "Server processing failed."
                        if rawErr.localizedCaseInsensitiveContains("empty transcript") {
                            meeting.processingError = "No speech detected in the recording. Please speak clearly near the mic and try again."
                        } else {
                            meeting.processingError = rawErr
                        }
                        try? modelContext.save()
                        return
                    }
                    try? modelContext.save()
                    delayNs = attempt < 15 ? 700_000_000 : (attempt < 45 ? 1_500_000_000 : 3_000_000_000)
                } catch {
                    // Transient network loss while polling: back off gracefully
                    delayNs = min(8_000_000_000, delayNs + 1_500_000_000)
                }
                try? await Task.sleep(nanoseconds: delayNs)
            }
            meeting.processingStatus = "failed"
            meeting.processingError = "Timed out waiting for job result. Tap Retry."
            try? modelContext.save()
        }
    }

    func applyJobResult(_ result: MeetingJobResultDTO, to meeting: Meeting, modelContext: ModelContext) {
        let ext = result.extraction
        let tr = result.transcription

        let currentIsAuto = meeting.title == "New Meeting"
            || meeting.title == "Untitled Meeting"
            || meeting.title.hasPrefix("Meeting ")

        let suggested = ext.suggested_meeting_name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let extractedTitle = ext.title.trimmingCharacters(in: .whitespacesAndNewlines)

        if !extractedTitle.isEmpty && (!extractedTitle.hasPrefix("Meeting ") || currentIsAuto) {
            meeting.title = extractedTitle
        } else if !suggested.isEmpty {
            meeting.title = suggested
        } else if currentIsAuto {
            meeting.title = "In-Person Discussion"
        }
        if tr.duration_ms > 0 {
            meeting.durationMs = tr.duration_ms
        }
        meeting.transcriptionEngineUsed = tr.engine_used
        meeting.summary = ext.summary
        meeting.keyPoints = ext.key_points
        meeting.decisions = ext.decisions
        meeting.openQuestions = ext.open_questions
        meeting.dependencies = ext.dependencies
        meeting.connections = ext.connections
        meeting.segments = tr.segments
        meeting.suggestedGroupName = ext.suggested_group_name
        meeting.brief60_90s = ext.brief_60_90s
        meeting.evalMetrics = result.metrics
        meeting.processingStatus = "completed"
        meeting.processingError = nil

        // Replace action items cleanly
        for old in meeting.actionItems {
            modelContext.delete(old)
        }
        meeting.actionItems = ext.action_items.map { item in
            let record = ActionItemRecord(
                text: item.text,
                evidence: item.evidence,
                timeMs: item.time_ms,
                status: item.status,
                uncertain: item.uncertain
            )
            record.meeting = meeting
            return record
        }

        // Update linked group's running brief on phone
        if let updatedBrief = ext.updated_group_brief, let group = meeting.group {
            group.applyRunningBrief(updatedBrief)
            scheduleGapReminder(groupName: group.name)
        }

        try? modelContext.save()

        // Fetch AI group link suggestion in background if standalone
        if meeting.group == nil {
            Task {
                await suggestGroupForUnlinkedMeeting(meeting: meeting, modelContext: modelContext)
            }
        }
    }

    private func suggestGroupForUnlinkedMeeting(meeting: Meeting, modelContext: ModelContext) async {
        let descriptor = FetchDescriptor<MeetingGroup>()
        guard let groups = try? modelContext.fetch(descriptor), !groups.isEmpty else { return }
        let candidates = groups.map {
            GroupSummaryCandidateDTO(
                group_id: $0.id,
                title: $0.name,
                short_summary: String($0.summary.prefix(240))
            )
        }
        if let suggestion = try? await BackendClient.shared.suggestGroupLink(
            meetingTitle: meeting.title,
            meetingSummary: meeting.summary,
            candidates: candidates
        ) {
            meeting.aiSuggestedGroupId = suggestion.suggested_group_id
            meeting.aiSuggestionReason = suggestion.reason
            try? modelContext.save()
        }
    }

    /// Background URLSession stream upload helper for resilient large-file transfers
    func enqueueBackgroundUploadRequest(_ request: URLRequest, bodyData: Data) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ease_bg_\(UUID().uuidString).bin")
        try? bodyData.write(to: tmp)
        let task = backgroundSession.uploadTask(with: request, fromFile: tmp)
        uploadTempFiles[task.taskIdentifier] = tmp
        task.resume()
    }
}

extension BackgroundJobCoordinator: URLSessionTaskDelegate {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        Task { @MainActor in
            if let tmp = uploadTempFiles.removeValue(forKey: task.taskIdentifier) {
                try? FileManager.default.removeItem(at: tmp)
            }
        }
    }
}

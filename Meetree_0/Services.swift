import AVFoundation
import Combine
import Foundation
import SwiftUI

#if os(iOS) || os(watchOS)
import WatchConnectivity
#endif

// -------------------------------------------------------------
// Audio Player Service (AVAudioPlayer for Timestamp Snippets)
// -------------------------------------------------------------
@MainActor
final class AudioPlayerService: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying = false
    @Published var currentPositionSeconds: Double = 0.0
    @Published var durationSeconds: Double = 0.0
    @Published var activeSnippetTitle: String?
    @Published var playbackError: String?

    private var audioPlayer: AVAudioPlayer?
    private var playbackTimer: Timer?

    func playSnippet(from fileURL: URL, startMs: Int, endMs: Int? = nil, title: String? = nil) {
        stop()
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            playbackError = "Audio recording is no longer on this device."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try? session.setActive(true)

            audioPlayer = try AVAudioPlayer(contentsOf: fileURL)
            audioPlayer?.delegate = self
            let startTime = max(0, Double(startMs) / 1000.0)
            durationSeconds = audioPlayer?.duration ?? 0.0
            if startTime < durationSeconds {
                audioPlayer?.currentTime = startTime
            }
            activeSnippetTitle = title
            audioPlayer?.play()
            isPlaying = true
            playbackError = nil

            playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self = self, let player = self.audioPlayer else { return }
                    self.currentPositionSeconds = player.currentTime
                    if let end = endMs {
                        let endTime = Double(end) / 1000.0
                        if player.currentTime >= endTime && endTime > startTime {
                            self.stop()
                        }
                    }
                }
            }
        } catch {
            playbackError = "Unable to play audio: \(error.localizedDescription)"
        }
    }

    func playAudio(from fileURL: URL) {
        playSnippet(from: fileURL, startMs: 0, endMs: nil, title: "Meeting Recording")
    }

    func pause() {
        audioPlayer?.pause()
        isPlaying = false
    }

    func resume() {
        audioPlayer?.play()
        isPlaying = true
    }

    func stop() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        activeSnippetTitle = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stop()
        }
    }
}

// -------------------------------------------------------------
// Speech Brief Service (AVSpeechSynthesizer for Brief Read-Aloud)
// -------------------------------------------------------------
@MainActor
final class SpeechBriefService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var isSpeaking = false
    @Published var isPaused = false
    @Published var currentText: String = ""
    @Published var speechRate: Float = AVSpeechUtteranceDefaultSpeechRate
    @Published var progressFraction: Double = 0.0

    private let synthesizer = AVSpeechSynthesizer()
    private var completionHandler: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speakBrief(script: String, rate: Float? = nil, completion: (() -> Void)? = nil) {
        stop()
        currentText = script
        completionHandler = completion
        progressFraction = 0.0

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: script)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-IN") ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = rate ?? speechRate
        utterance.volume = 1.0

        isSpeaking = true
        isPaused = false
        synthesizer.speak(utterance)
    }

    func pause() {
        guard synthesizer.isSpeaking else { return }
        synthesizer.pauseSpeaking(at: .immediate)
        isPaused = true
        isSpeaking = false
    }

    func resume() {
        guard synthesizer.isPaused else { return }
        synthesizer.continueSpeaking()
        isPaused = false
        isSpeaking = true
    }

    func stop() {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        isPaused = false
        progressFraction = 0.0
        completionHandler = nil
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            let total = max(1, utterance.speechString.utf16.count)
            self.progressFraction = min(1.0, Double(characterRange.location + characterRange.length) / Double(total))
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            self.isPaused = false
            self.progressFraction = 1.0
            self.completionHandler?()
            self.completionHandler = nil
        }
    }
}

typealias SystemHaptics = EaseHaptics

// -------------------------------------------------------------
// Backend Errors (Honest Failures, Zero Fake Data)
// -------------------------------------------------------------
enum BackendError: LocalizedError {
    case invalidURL
    case serverError(statusCode: Int, message: String)
    case decodingError(String)
    case networkError(String)
    case audioMissing

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid backend URL. Check Settings."
        case .serverError(let code, let msg):
            return "Server error (\(code)): \(msg)"
        case .decodingError(let msg):
            return "Unexpected server response: \(msg)"
        case .networkError(let msg):
            return "Connection error: \(msg)"
        case .audioMissing:
            return "Audio file is missing on device."
        }
    }
}

struct BackendHealthResponse: Codable {
    let status: String
    let model: String
    let allowed_models: [String]
    let embedding_model: String
}

// -------------------------------------------------------------
// Stateless Backend API Client
// - Device Keychain auth
// - Exponential backoff retry on 429 / 5xx
// - Idempotency keys
// - Job submit -> poll -> ack hard delete
// - Zero fallback/mock data
// -------------------------------------------------------------
@MainActor
final class BackendClient: ObservableObject {
    static let shared = BackendClient()

    @Published var baseURL: String = AppSettings.serverHost
    @Published var isOnline: Bool = false
    @Published var allowedModels: [String] = []
    @Published var activeModelName: String = ""

    private init() {
        self.baseURL = AppSettings.serverHost
    }

    func reloadBaseURL() {
        self.baseURL = AppSettings.serverHost
    }

    /// Probes current baseURL quickly and auto-recovers using Mac Bonjour / fallback LAN hosts
    /// when a cached LAN IP becomes stale after switching Wi-Fi networks.
    @discardableResult
    func ensureReachableBaseURL() async -> Bool {
        if await pingHealth(at: baseURL, timeout: 2.5) {
            isOnline = true
            return true
        }
        let candidates = AppSettings.fallbackServerHosts.filter { $0 != baseURL }
        let matchedHost: String? = await withTaskGroup(of: String?.self) { group in
            for candidate in candidates {
                group.addTask {
                    guard let url = URL(string: "\(candidate)/health") else { return nil }
                    var req = URLRequest(url: url)
                    req.timeoutInterval = 3.0
                    do {
                        let (_, resp) = try await URLSession.shared.data(for: req)
                        if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                            return candidate
                        }
                    } catch {}
                    return nil
                }
            }
            for await result in group {
                if let hit = result {
                    group.cancelAll()
                    return hit
                }
            }
            return nil
        }
        if let hit = matchedHost, await pingHealth(at: hit, timeout: 2.5) {
            baseURL = hit
            AppSettings.serverHost = hit
            DeviceAuthService.shared.clearCredentials()
            isOnline = true
            return true
        }
        isOnline = false
        return false
    }

    private func pingHealth(at host: String, timeout: TimeInterval) async -> Bool {
        guard let url = URL(string: "\(host)/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let health = try? JSONDecoder().decode(ServerHealthDTO.self, from: data) else {
                return false
            }
            allowedModels = health.allowed_models
            activeModelName = health.model
            return true
        } catch {
            return false
        }
    }

    func testConnection() async -> Result<ServerHealthDTO, BackendError> {
        _ = await ensureReachableBaseURL()
        guard let url = URL(string: "\(baseURL)/health") else {
            isOnline = false
            return .failure(.invalidURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4.0
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                isOnline = false
                return .failure(.networkError("No HTTP response"))
            }
            guard (200...299).contains(http.statusCode) else {
                isOnline = false
                return .failure(.serverError(statusCode: http.statusCode, message: "Health check failed"))
            }
            let health = try JSONDecoder().decode(ServerHealthDTO.self, from: data)
            isOnline = true
            allowedModels = health.allowed_models
            activeModelName = health.model
            return .success(health)
        } catch {
            isOnline = false
            return .failure(.networkError(error.localizedDescription))
        }
    }

    func ensureDeviceRegistered() async throws -> (deviceId: String, token: String) {
        if let devId = DeviceAuthService.shared.deviceId,
           let token = DeviceAuthService.shared.deviceToken {
            return (devId, token)
        }
        if !isOnline {
            _ = await ensureReachableBaseURL()
        }
        guard let url = URL(string: "\(baseURL)/auth/register-device") else {
            throw BackendError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = ["attestation_mode": DeviceAuthService.shared.attestationMode]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await performWithRetry(req)
        let reg = try JSONDecoder().decode(DeviceRegisterDTO.self, from: data)
        DeviceAuthService.shared.saveCredentials(deviceId: reg.device_id, token: reg.device_token)
        return (reg.device_id, reg.device_token)
    }

    private func authorizedRequest(url: URL, method: String, timeout: TimeInterval = 30.0) async throws -> URLRequest {
        let creds = try await ensureDeviceRegistered()
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(creds.deviceId, forHTTPHeaderField: "X-Device-ID")
        req.setValue(creds.token, forHTTPHeaderField: "X-Device-Token")
        return req
    }

    private func performWithRetry(_ request: URLRequest, maxAttempts: Int = 3) async throws -> (Data, HTTPURLResponse) {
        var lastError: Error = BackendError.networkError("Unknown failure")
        for attempt in 0..<maxAttempts {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw BackendError.networkError("Invalid HTTP response")
                }
                if (200...299).contains(http.statusCode) {
                    isOnline = true
                    return (data, http)
                }
                if http.statusCode == 401 && attempt == 0 {
                    // Re-register device once if server DB was reset in dev
                    DeviceAuthService.shared.clearCredentials()
                    var refreshed = request
                    if let creds = try? await ensureDeviceRegistered() {
                        refreshed.setValue(creds.deviceId, forHTTPHeaderField: "X-Device-ID")
                        refreshed.setValue(creds.token, forHTTPHeaderField: "X-Device-Token")
                        let (retryData, retryResp) = try await URLSession.shared.data(for: refreshed)
                        if let retryHttp = retryResp as? HTTPURLResponse, (200...299).contains(retryHttp.statusCode) {
                            return (retryData, retryHttp)
                        }
                    }
                }
                let errMsg = String(data: data, encoding: .utf8) ?? "Server error"
                if (http.statusCode == 429 || http.statusCode >= 500) && attempt < maxAttempts - 1 {
                    let delayNs = UInt64(pow(2.0, Double(attempt)) * 0.8 * 1_000_000_000)
                    try await Task.sleep(nanoseconds: delayNs)
                    continue
                }
                throw BackendError.serverError(statusCode: http.statusCode, message: errMsg)
            } catch let err as BackendError {
                lastError = err
                if case .serverError(let code, _) = err, code < 500, code != 429 {
                    throw err
                }
            } catch {
                lastError = BackendError.networkError(error.localizedDescription)
                // If the host IP became stale across Wi-Fi networks, auto-recover to .local / fallback host
                if attempt == 0, let origURL = request.url, await ensureReachableBaseURL() {
                    if let newBase = URL(string: baseURL),
                       var comps = URLComponents(url: origURL, resolvingAgainstBaseURL: false) {
                        comps.scheme = newBase.scheme
                        comps.host = newBase.host
                        comps.port = newBase.port
                        if let updatedURL = comps.url {
                            var updatedReq = request
                            updatedReq.url = updatedURL
                            if let creds = try? await ensureDeviceRegistered() {
                                updatedReq.setValue(creds.deviceId, forHTTPHeaderField: "X-Device-ID")
                                updatedReq.setValue(creds.token, forHTTPHeaderField: "X-Device-Token")
                            }
                            if let (retriedData, retriedResp) = try? await URLSession.shared.data(for: updatedReq),
                               let retriedHttp = retriedResp as? HTTPURLResponse,
                               (200...299).contains(retriedHttp.statusCode) {
                                return (retriedData, retriedHttp)
                            }
                        }
                    }
                }
                if attempt < maxAttempts - 1 {
                    let delayNs = UInt64(pow(2.0, Double(attempt)) * 0.8 * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: delayNs)
                    continue
                }
            }
        }
        throw lastError
    }

    // ---------------------------------------------------------
    // Stateless Meeting Job Endpoints
    // ---------------------------------------------------------
    func submitMeetingJob(
        audioURL: URL?,
        transcriptSegments: [TranscriptSegmentDTO]?,
        meetingTitle: String?,
        domain: String,
        durationMs: Int,
        transcriptionEngine: String,
        speakerLabelling: Bool,
        participantCount: Int,
        groupRunningBrief: RunningBriefDTO?,
        previousMeetingId: String?,
        previousMeetingSummary: String?,
        notesContext: String?,
        ocrContext: String?,
        modelOverride: String?,
        idempotencyKey: String
    ) async throws -> JobCreatedDTO {
        if !isOnline {
            _ = await ensureReachableBaseURL()
        }
        guard let url = URL(string: "\(baseURL)/jobs/meetings") else {
            throw BackendError.invalidURL
        }
        var request = try await authorizedRequest(url: url, method: "POST", timeout: 120.0)
        request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }

        if let title = meetingTitle, !title.isEmpty { appendField("meeting_title", title) }
        appendField("domain", domain)
        appendField("duration_ms", String(durationMs))
        appendField("transcription_engine", transcriptionEngine)
        appendField("speaker_labelling", speakerLabelling ? "true" : "false")
        appendField("participant_count", String(max(1, participantCount)))
        if let prevId = previousMeetingId { appendField("previous_meeting_id", prevId) }
        if let prevSum = previousMeetingSummary { appendField("previous_meeting_summary", prevSum) }
        if let notes = notesContext, !notes.isEmpty { appendField("notes_context", notes) }
        if let ocr = ocrContext, !ocr.isEmpty { appendField("ocr_context", ocr) }
        if let model = modelOverride, !model.isEmpty { appendField("model_override", model) }

        if let brief = groupRunningBrief,
           let briefData = try? JSONEncoder().encode(brief),
           let briefJSON = String(data: briefData, encoding: .utf8) {
            appendField("group_running_brief_json", briefJSON)
        }
        if let segs = transcriptSegments,
           let segData = try? JSONEncoder().encode(segs),
           let segJSON = String(data: segData, encoding: .utf8) {
            appendField("transcript_segments_json", segJSON)
        }
        if let audioURL = audioURL {
            guard FileManager.default.fileExists(atPath: audioURL.path) else {
                throw BackendError.audioMissing
            }
            let audioData = try Data(contentsOf: audioURL)
            let ext = audioURL.pathExtension.lowercased()
            let mimeType: String
            switch ext {
            case "wav", "wave": mimeType = "audio/wav"
            case "mp3": mimeType = "audio/mpeg"
            default: mimeType = "audio/mp4"
            }
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"audio\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".utf8))
            body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
            body.append(audioData)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        request.httpBody = body

        let (data, _) = try await performWithRetry(request)
        return try JSONDecoder().decode(JobCreatedDTO.self, from: data)
    }

    func fetchJobStatus(jobId: String) async throws -> JobStatusDTO {
        guard let url = URL(string: "\(baseURL)/jobs/\(jobId)") else {
            throw BackendError.invalidURL
        }
        let request = try await authorizedRequest(url: url, method: "GET", timeout: 15.0)
        let (data, _) = try await performWithRetry(request)
        return try JSONDecoder().decode(JobStatusDTO.self, from: data)
    }

    func ackJob(jobId: String) async throws -> JobAckDTO {
        guard let url = URL(string: "\(baseURL)/jobs/\(jobId)/ack") else {
            throw BackendError.invalidURL
        }
        let request = try await authorizedRequest(url: url, method: "POST", timeout: 15.0)
        let (data, _) = try await performWithRetry(request)
        return try JSONDecoder().decode(JobAckDTO.self, from: data)
    }

    // ---------------------------------------------------------
    // Link Suggestion, Brief Revision, Embeddings, Ask, Shares
    // ---------------------------------------------------------
    func suggestGroupLink(
        meetingTitle: String,
        meetingSummary: String,
        candidates: [GroupSummaryCandidateDTO]
    ) async throws -> GroupLinkSuggestionResponseDTO {
        guard let url = URL(string: "\(baseURL)/groups/suggest-link") else {
            throw BackendError.invalidURL
        }
        var req = try await authorizedRequest(url: url, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct ReqBody: Encodable {
            let meeting_title: String
            let meeting_summary: String
            let candidate_groups: [GroupSummaryCandidateDTO]
        }
        req.httpBody = try JSONEncoder().encode(
            ReqBody(meeting_title: meetingTitle, meeting_summary: meetingSummary, candidate_groups: candidates)
        )
        let (data, _) = try await performWithRetry(req)
        return try JSONDecoder().decode(GroupLinkSuggestionResponseDTO.self, from: data)
    }

    func reviseGroupBrief(
        groupId: String,
        groupName: String,
        currentBrief: RunningBriefDTO,
        correctedItemType: String,
        originalText: String,
        correctedText: String,
        meetingTitle: String
    ) async throws -> RunningBriefDTO {
        guard let url = URL(string: "\(baseURL)/groups/revise-brief") else {
            throw BackendError.invalidURL
        }
        var req = try await authorizedRequest(url: url, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct ReqBody: Encodable {
            let group_id: String
            let group_name: String
            let current_brief: RunningBriefDTO
            let corrected_item_type: String
            let original_text: String
            let corrected_text: String
            let meeting_title: String
        }
        req.httpBody = try JSONEncoder().encode(
            ReqBody(
                group_id: groupId,
                group_name: groupName,
                current_brief: currentBrief,
                corrected_item_type: correctedItemType,
                original_text: originalText,
                corrected_text: correctedText,
                meeting_title: meetingTitle
            )
        )
        let (data, _) = try await performWithRetry(req)
        return try JSONDecoder().decode(RunningBriefDTO.self, from: data)
    }

    func embedTexts(_ texts: [String]) async throws -> EmbeddingResponseDTO {
        guard let url = URL(string: "\(baseURL)/embeddings") else {
            throw BackendError.invalidURL
        }
        var req = try await authorizedRequest(url: url, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["texts": texts])
        let (data, _) = try await performWithRetry(req)
        return try JSONDecoder().decode(EmbeddingResponseDTO.self, from: data)
    }

    func askMeetings(
        question: String,
        groupBrief: RunningBriefDTO?,
        meetings: [AskMeetingContextDTO]
    ) async throws -> AskResponseDTO {
        guard let url = URL(string: "\(baseURL)/ask") else {
            throw BackendError.invalidURL
        }
        var req = try await authorizedRequest(url: url, method: "POST", timeout: 45.0)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct ReqBody: Encodable {
            let question: String
            let group_brief: RunningBriefDTO?
            let meetings: [AskMeetingContextDTO]
        }
        req.httpBody = try JSONEncoder().encode(ReqBody(question: question, group_brief: groupBrief, meetings: meetings))
        let (data, _) = try await performWithRetry(req)
        return try JSONDecoder().decode(AskResponseDTO.self, from: data)
    }

    func createEncryptedShare(
        ciphertextB64: String,
        nonceB64: String,
        expiresIn: String,
        asOf: String
    ) async throws -> ShareCreateResponseDTO {
        guard let url = URL(string: "\(baseURL)/shares") else {
            throw BackendError.invalidURL
        }
        var req = try await authorizedRequest(url: url, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct ReqBody: Encodable {
            let ciphertext_b64: String
            let nonce_b64: String
            let expires_in: String
            let as_of: String
        }
        req.httpBody = try JSONEncoder().encode(
            ReqBody(ciphertext_b64: ciphertextB64, nonce_b64: nonceB64, expires_in: expiresIn, as_of: asOf)
        )
        let (data, _) = try await performWithRetry(req)
        return try JSONDecoder().decode(ShareCreateResponseDTO.self, from: data)
    }

    func revokeShare(token: String) async throws {
        guard let url = URL(string: "\(baseURL)/shares/\(token)") else {
            throw BackendError.invalidURL
        }
        let req = try await authorizedRequest(url: url, method: "DELETE")
        _ = try await performWithRetry(req)
    }
}

// -------------------------------------------------------------
// Apple Watch Connectivity Manager (v1.1)
// -------------------------------------------------------------
#if os(iOS) || os(watchOS)
@MainActor
final class WatchConnectivityManager: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchConnectivityManager()

    @Published var isWatchPaired: Bool = false
    @Published var isWatchAppInstalled: Bool = false
    @Published var isWatchReachable: Bool = false
    @Published var compatibilityNote: String = "Pair an Apple Watch (Series 9+ recommended for wrist gestures)."

    var onRemoteStartRequested: (() -> Result<Void, Error>)?
    var onRemoteStopRequested: (() -> Void)?

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    func updateRecordingState(isRecording: Bool, timerText: String) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["isRecording": isRecording, "timerText": timerText], replyHandler: nil, errorHandler: nil)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            #if os(iOS)
            self.isWatchPaired = session.isPaired
            self.isWatchAppInstalled = session.isWatchAppInstalled
            #endif
            self.isWatchReachable = session.isReachable
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            guard let command = message["command"] as? String else { return }
            if command == "START" {
                if let handler = self.onRemoteStartRequested {
                    switch handler() {
                    case .success:
                        replyHandler(["success": true, "message": "Recording started on iPhone."])
                    case .failure(let err):
                        replyHandler(["success": false, "message": err.localizedDescription])
                    }
                } else {
                    replyHandler([
                        "success": false,
                        "message": "Open Meetree on your iPhone to start the microphone (iOS blocks background mic activation)."
                    ])
                }
            } else if command == "STOP" {
                self.onRemoteStopRequested?()
                replyHandler(["success": true, "message": "Recording stopped."])
            }
        }
    }
}
#endif

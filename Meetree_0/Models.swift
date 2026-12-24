import Foundation
import SwiftData

// -------------------------------------------------------------
// SwiftData Persistent Models (Phone = Single Source of Truth)
// Single entity: Meeting + MeetingGroup (NO Project / Space).
// -------------------------------------------------------------

@Model
final class MeetingGroup {
    @Attribute(.unique) var id: String
    var name: String
    var summary: String
    var decisionsJSON: Data?
    var openQuestionsJSON: Data?
    var commitmentsJSON: Data?
    var keyNamesJSON: Data?
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .nullify, inverse: \Meeting.group)
    var meetings: [Meeting] = []

    init(
        id: String = UUID().uuidString,
        name: String,
        summary: String = "",
        decisions: [String] = [],
        openQuestions: [String] = [],
        commitments: [String] = [],
        keyNames: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.decisionsJSON = try? JSONEncoder().encode(decisions)
        self.openQuestionsJSON = try? JSONEncoder().encode(openQuestions)
        self.commitmentsJSON = try? JSONEncoder().encode(commitments)
        self.keyNamesJSON = try? JSONEncoder().encode(keyNames)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var decisions: [String] {
        get { (decisionsJSON.flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? [] }
        set { decisionsJSON = try? JSONEncoder().encode(newValue) }
    }

    var openQuestions: [String] {
        get { (openQuestionsJSON.flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? [] }
        set { openQuestionsJSON = try? JSONEncoder().encode(newValue) }
    }

    var commitments: [String] {
        get { (commitmentsJSON.flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? [] }
        set { commitmentsJSON = try? JSONEncoder().encode(newValue) }
    }

    var keyNames: [String] {
        get { (keyNamesJSON.flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? [] }
        set { keyNamesJSON = try? JSONEncoder().encode(newValue) }
    }

    func toRunningBriefDTO() -> RunningBriefDTO {
        RunningBriefDTO(
            group_id: id,
            group_name: name,
            summary: summary,
            decisions: decisions,
            open_questions: openQuestions,
            commitments: commitments,
            key_names: keyNames,
            updated_at: updatedAt.ISO8601Format()
        )
    }

    func applyRunningBrief(_ brief: RunningBriefDTO) {
        name = brief.group_name
        summary = brief.summary
        decisions = brief.decisions
        openQuestions = brief.open_questions
        commitments = brief.commitments
        keyNames = brief.key_names
        updatedAt = Date()
    }
}

@Model
final class Meeting {
    @Attribute(.unique) var id: String
    var title: String
    var domain: String
    var agenda: String = ""
    var venue: String = ""
    var createdAt: Date
    var durationMs: Int
    var localAudioFileName: String?
    var calendarEventIdentifier: String?

    // Processing & Job State
    var jobId: String?
    var processingStatus: String // "recording" | "queued" | "transcribing" | "extracting" | "completed" | "failed"
    var processingError: String?
    var transcriptionEngineUsed: String // "gemini" | "apple_speech_analyzer"
    var speakerLabellingEnabled: Bool
    var isReviewed: Bool
    var isDemoData: Bool

    // Extracted MoM Payload
    var summary: String
    var brief60_90s: String
    var suggestedGroupName: String?
    var aiSuggestedGroupId: String?
    var aiSuggestionReason: String?
    var typedNotes: String

    // Structured JSON Blobs
    var participantsJSON: Data?
    var keyPointsJSON: Data?
    var decisionsJSON: Data?
    var openQuestionsJSON: Data?
    var dependenciesJSON: Data?
    var connectionsJSON: Data?
    var segmentsJSON: Data?
    var speakerMappingsJSON: Data?
    var evalMetricsJSON: Data?
    var embeddingJSON: Data?

    var group: MeetingGroup?
    var linkedFromMeetingId: String?

    @Relationship(deleteRule: .cascade, inverse: \ActionItemRecord.meeting)
    var actionItems: [ActionItemRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \AttachmentRecord.meeting)
    var attachments: [AttachmentRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \ShareLinkRecord.meeting)
    var shareLinks: [ShareLinkRecord] = []

    init(
        id: String = UUID().uuidString,
        title: String = "Untitled Meeting",
        domain: String = "General",
        agenda: String = "",
        venue: String = "",
        createdAt: Date = Date(),
        durationMs: Int = 0,
        localAudioFileName: String? = nil,
        calendarEventIdentifier: String? = nil,
        processingStatus: String = "recording",
        transcriptionEngineUsed: String = "gemini",
        speakerLabellingEnabled: Bool = false,
        isReviewed: Bool = false,
        isDemoData: Bool = false,
        summary: String = "",
        brief60_90s: String = "",
        typedNotes: String = "",
        participants: [ParticipantContact] = []
    ) {
        self.id = id
        self.title = title
        self.domain = domain
        self.agenda = agenda
        self.venue = venue
        self.createdAt = createdAt
        self.durationMs = durationMs
        self.localAudioFileName = localAudioFileName
        self.calendarEventIdentifier = calendarEventIdentifier
        self.processingStatus = processingStatus
        self.transcriptionEngineUsed = transcriptionEngineUsed
        self.speakerLabellingEnabled = speakerLabellingEnabled
        self.isReviewed = isReviewed
        self.isDemoData = isDemoData
        self.summary = summary
        self.brief60_90s = brief60_90s
        self.typedNotes = typedNotes
        self.participantsJSON = try? JSONEncoder().encode(participants)
    }

    var participants: [ParticipantContact] {
        get { (participantsJSON.flatMap { try? JSONDecoder().decode([ParticipantContact].self, from: $0) }) ?? [] }
        set { participantsJSON = try? JSONEncoder().encode(newValue) }
    }

    var keyPoints: [String] {
        get { (keyPointsJSON.flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? [] }
        set { keyPointsJSON = try? JSONEncoder().encode(newValue) }
    }

    var decisions: [DecisionDTO] {
        get { (decisionsJSON.flatMap { try? JSONDecoder().decode([DecisionDTO].self, from: $0) }) ?? [] }
        set { decisionsJSON = try? JSONEncoder().encode(newValue) }
    }

    var openQuestions: [OpenQuestionDTO] {
        get { (openQuestionsJSON.flatMap { try? JSONDecoder().decode([OpenQuestionDTO].self, from: $0) }) ?? [] }
        set { openQuestionsJSON = try? JSONEncoder().encode(newValue) }
    }

    var dependencies: [DependencyDTO] {
        get { (dependenciesJSON.flatMap { try? JSONDecoder().decode([DependencyDTO].self, from: $0) }) ?? [] }
        set { dependenciesJSON = try? JSONEncoder().encode(newValue) }
    }

    var connections: [ConnectionDTO] {
        get { (connectionsJSON.flatMap { try? JSONDecoder().decode([ConnectionDTO].self, from: $0) }) ?? [] }
        set { connectionsJSON = try? JSONEncoder().encode(newValue) }
    }

    var segments: [TranscriptSegmentDTO] {
        get { (segmentsJSON.flatMap { try? JSONDecoder().decode([TranscriptSegmentDTO].self, from: $0) }) ?? [] }
        set { segmentsJSON = try? JSONEncoder().encode(newValue) }
    }

    var speakerMappings: [String: String] {
        get { (speakerMappingsJSON.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }) ?? [:] }
        set { speakerMappingsJSON = try? JSONEncoder().encode(newValue) }
    }

    var evalMetrics: EvalRunMetricsDTO? {
        get { evalMetricsJSON.flatMap { try? JSONDecoder().decode(EvalRunMetricsDTO.self, from: $0) } }
        set { evalMetricsJSON = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var embedding: [Double] {
        get { (embeddingJSON.flatMap { try? JSONDecoder().decode([Double].self, from: $0) }) ?? [] }
        set { embeddingJSON = try? JSONEncoder().encode(newValue) }
    }

    var audioURL: URL? {
        guard let name = localAudioFileName else { return nil }
        return DataProtectionService.audioDirectoryURL().appendingPathComponent(name)
    }

    var agendaPoints: [String] {
        agenda
            .components(separatedBy: CharacterSet(charactersIn: "\n•;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    func displaySpeakerName(for rawLabel: String) -> String {
        speakerMappings[rawLabel] ?? rawLabel
    }
}

struct TaskCommentDTO: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var author: String
    var text: String
    var timestamp: String
}

enum ActionItemDisplayStatus: String, CaseIterable, Identifiable {
    case pending = "To Do"
    case inProgress = "In Progress"
    case completed = "Completed"

    var id: String { rawValue }
}

@Model
final class ActionItemRecord {
    @Attribute(.unique) var id: String
    var text: String
    var evidence: String
    var timeMs: Int
    var status: String // "open" | "in_progress" | "done" | "not_relevant"
    var owner: String = "Me"
    var assignedBy: String = "Me"
    var dueLabel: String? = nil
    var important: Bool = false
    var commentsJSON: Data? = nil
    var uncertain: Bool
    var createdAt: Date

    var meeting: Meeting?

    init(
        id: String = UUID().uuidString,
        text: String,
        evidence: String = "",
        timeMs: Int = 0,
        status: String = "open",
        owner: String = "Me",
        assignedBy: String = "Me",
        dueLabel: String? = nil,
        important: Bool = false,
        comments: [TaskCommentDTO] = [],
        uncertain: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.evidence = evidence
        self.timeMs = timeMs
        self.status = status
        self.owner = owner
        self.assignedBy = assignedBy
        self.dueLabel = dueLabel
        self.important = important
        self.commentsJSON = comments.isEmpty ? nil : (try? JSONEncoder().encode(comments))
        self.uncertain = uncertain
        self.createdAt = createdAt
    }

    var comments: [TaskCommentDTO] {
        get { (commentsJSON.flatMap { try? JSONDecoder().decode([TaskCommentDTO].self, from: $0) }) ?? [] }
        set { commentsJSON = try? JSONEncoder().encode(newValue) }
    }

    var displayStatus: ActionItemDisplayStatus {
        switch status {
        case "done": return .completed
        case "in_progress": return .inProgress
        default: return .pending
        }
    }

    var isOpen: Bool {
        status == "open" || status == "in_progress"
    }
}

@Model
final class AttachmentRecord {
    @Attribute(.unique) var id: String
    var fileName: String
    var kind: String // "image" | "scan" | "document"
    var extractedOCRText: String
    var createdAt: Date

    var meeting: Meeting?

    init(
        id: String = UUID().uuidString,
        fileName: String,
        kind: String,
        extractedOCRText: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.fileName = fileName
        self.kind = kind
        self.extractedOCRText = extractedOCRText
        self.createdAt = createdAt
    }

    var fileURL: URL {
        DataProtectionService.attachmentsDirectoryURL().appendingPathComponent(fileName)
    }
}

@Model
final class ShareLinkRecord {
    @Attribute(.unique) var token: String
    var shareURLString: String
    var expiresAt: Date
    var asOf: Date
    var revoked: Bool
    var createdAt: Date

    var meeting: Meeting?

    init(
        token: String,
        shareURLString: String,
        expiresAt: Date,
        asOf: Date = Date(),
        revoked: Bool = false,
        createdAt: Date = Date()
    ) {
        self.token = token
        self.shareURLString = shareURLString
        self.expiresAt = expiresAt
        self.asOf = asOf
        self.revoked = revoked
        self.createdAt = createdAt
    }
}

@Model
final class ConsentLogRecord {
    @Attribute(.unique) var id: String
    var meetingId: String
    var confirmedText: String
    var timestamp: Date

    init(
        id: String = UUID().uuidString,
        meetingId: String,
        confirmedText: String = "I've told the participants",
        timestamp: Date = Date()
    ) {
        self.id = id
        self.meetingId = meetingId
        self.confirmedText = confirmedText
        self.timestamp = timestamp
    }
}

// -------------------------------------------------------------
// Codable Value Types & API DTOs (Zero Project/Space Terms)
// -------------------------------------------------------------

struct ParticipantContact: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var phone: String = ""
    var email: String = ""
    var alias: String = ""
}

struct TranscriptSegmentDTO: Codable, Identifiable, Hashable {
    var id: String { "\(speaker_label)_\(start_ms)_\(text.hashValue)" }
    var speaker_label: String
    var start_ms: Int
    var end_ms: Int
    var text: String
}

struct TranscriptionResultDTO: Codable {
    var duration_ms: Int
    var language: String
    var segments: [TranscriptSegmentDTO]
    var full_text: String
    var engine_used: String
    var input_tokens: Int
    var output_tokens: Int
    var latency_ms: Int
    var model_name: String
}

struct RunningBriefDTO: Codable, Hashable {
    var group_id: String
    var group_name: String
    var summary: String
    var decisions: [String]
    var open_questions: [String]
    var commitments: [String]
    var key_names: [String]
    var updated_at: String
}

struct DecisionDTO: Codable, Identifiable, Hashable {
    var id: String { "\(time_ms)_\(text.hashValue)" }
    var text: String
    var evidence: String
    var time_ms: Int
    var uncertain: Bool
}

struct OpenQuestionDTO: Codable, Identifiable, Hashable {
    var id: String { "\(time_ms)_\(text.hashValue)" }
    var text: String
    var evidence: String
    var time_ms: Int
    var uncertain: Bool
}

struct DependencyDTO: Codable, Identifiable, Hashable {
    var id: String { "\(time_ms)_\(description.hashValue)" }
    var waiting_person: String
    var blocking_person: String
    var description: String
    var evidence: String
    var time_ms: Int
    var uncertain: Bool
}

struct ActionItemDTO: Codable, Identifiable, Hashable {
    var id: String { "\(time_ms)_\(text.hashValue)" }
    var text: String
    var evidence: String
    var time_ms: Int
    var status: String
    var uncertain: Bool
}

struct ConnectionDTO: Codable, Identifiable, Hashable {
    var id: String { "\(type)_\(with_meeting_id)_\(time_ms)" }
    var type: String // "CONFIRMS" | "CONTRADICTS" | "UPDATES"
    var with_meeting_id: String
    var note: String
    var evidence: String
    var time_ms: Int
}

struct MeetingExtractionDTO: Codable {
    var title: String
    var summary: String
    var key_points: [String]
    var decisions: [DecisionDTO]
    var open_questions: [OpenQuestionDTO]
    var dependencies: [DependencyDTO]
    var action_items: [ActionItemDTO]
    var connections: [ConnectionDTO]
    var updated_group_brief: RunningBriefDTO?
    var suggested_group_name: String?
    var suggested_meeting_name: String?
    var brief_60_90s: String
}

struct StageMetricsDTO: Codable, Identifiable, Hashable {
    var id: String { stage }
    var stage: String
    var model_name: String
    var input_tokens: Int
    var output_tokens: Int
    var latency_ms: Int
    var estimated_cost_usd: Double
}

struct EvalRunMetricsDTO: Codable, Hashable {
    var job_id: String
    var transcription_engine: String
    var model_name: String
    var stt_latency_ms: Int
    var extraction_latency_ms: Int
    var total_latency_ms: Int
    var input_tokens: Int
    var output_tokens: Int
    var estimated_cost_usd: Double
    var validation_errors: [String]
    var stages: [StageMetricsDTO]
}

struct MeetingJobResultDTO: Codable {
    var job_id: String
    var transcription: TranscriptionResultDTO
    var extraction: MeetingExtractionDTO
    var metrics: EvalRunMetricsDTO
}

struct JobCreatedDTO: Codable {
    var job_id: String
    var status: String
    var expires_at: String
}

struct JobStatusDTO: Codable {
    var job_id: String
    var status: String
    var stage_message: String
    var result: MeetingJobResultDTO?
    var error_code: String?
    var error_message: String?
    var created_at: String
    var updated_at: String
    var expires_at: String
}

struct JobAckDTO: Codable {
    var job_id: String
    var deleted: Bool
}

struct DeviceRegisterDTO: Codable {
    var device_id: String
    var device_token: String
    var attestation_mode: String
}

struct GroupSummaryCandidateDTO: Codable {
    var group_id: String
    var title: String
    var short_summary: String
}

struct GroupLinkSuggestionResponseDTO: Codable {
    var suggested_group_id: String?
    var reason: String
}

struct EmbeddingResponseDTO: Codable {
    var model_name: String
    var embeddings: [[Double]]
}

struct AskMeetingContextDTO: Codable {
    var meeting_id: String
    var meeting_title: String
    var created_at: String
    var summary: String
    var key_points: [String]
    var decisions: [DecisionDTO]
    var open_questions: [OpenQuestionDTO]
    var action_items: [ActionItemDTO]
}

struct AskCitationDTO: Codable, Identifiable, Hashable {
    var id: String { "\(meeting_id)_\(time_ms)_\(evidence.hashValue)" }
    var meeting_id: String
    var meeting_title: String
    var evidence: String
    var time_ms: Int
}

struct AskResponseDTO: Codable {
    var answer: String
    var citations: [AskCitationDTO]
    var model_name: String
    var input_tokens: Int
    var output_tokens: Int
}

struct ShareCreateResponseDTO: Codable {
    var token: String
    var share_path: String
    var expires_at: String
    var as_of: String
}

struct ServerHealthDTO: Codable {
    var status: String
    var model: String
    var allowed_models: [String]
    var embedding_model: String
    var gemini_configured: Bool?
}

// -------------------------------------------------------------
// App Settings (NO API keys or model hardcoding in production)
// -------------------------------------------------------------
enum TranscriptionEngineChoice: String, CaseIterable, Identifiable {
    case gemini = "gemini"
    case appleSpeechAnalyzer = "apple_speech_analyzer"
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .gemini: return "Gemini AI (Fast · EN/HI/Hinglish)"
        case .appleSpeechAnalyzer: return "Apple On-Device Speech"
        }
    }
}

enum SpeechLanguageChoice: String, CaseIterable, Identifiable {
    case auto = "auto"
    case hinglishGemini = "hinglish"
    case englishIndia = "en-IN"
    case hindi = "hi-IN"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .auto: return "Auto (Hindi, Hinglish & English)"
        case .hinglishGemini: return "Hinglish Mixed"
        case .englishIndia: return "English"
        case .hindi: return "Hindi"
        }
    }
}

enum AppSettings {
    private static let serverHostKey = "MEETREE_SERVER_HOST"
    private static let hasSeenFirstLaunchKey = "MEETREE_FIRST_LAUNCH_CONSENT_DONE"
    private static let sessionConsentConfirmedKey = "MEETREE_SESSION_CONSENT_CONFIRMED"
    private static let appLockEnabledKey = "MEETREE_APP_LOCK_ENABLED"
    private static let speakerLabellingKey = "MEETREE_SPEAKER_LABELLING"
    private static let speechLanguageKey = "MEETREE_SPEECH_LANGUAGE"
    private static let userDisplayNameKey = "MEETREE_USER_DISPLAY_NAME"
    private static let userRoleKey = "MEETREE_USER_ROLE"
    private static let userEmailKey = "MEETREE_USER_EMAIL"
    private static let privacyModeKey = "MEETREE_PRIVACY_MODE"
    private static let watchSyncKey = "MEETREE_WATCH_SYNC"
    private static let watchPairedKey = "MEETREE_WATCH_PAIRED"
    private static let siriEnabledKey = "MEETREE_SIRI_ENABLED"
    private static let autoTranscribeKey = "MEETREE_AUTO_TRANSCRIBE"
    private static let smartHighlightsKey = "MEETREE_SMART_HIGHLIGHTS"
    private static let hapticBookmarksKey = "MEETREE_HAPTIC_BOOKMARKS"
    private static let notificationsEnabledKey = "MEETREE_NOTIFICATIONS_ENABLED"
    private static let debugEngineKey = "MEETREE_DEBUG_TRANSCRIPTION_ENGINE"
    private static let debugDemoDataKey = "MEETREE_DEBUG_DEMO_DATA"

    static var serverHost: String {
        get {
            if let host = UserDefaults.standard.string(forKey: serverHostKey), !host.isEmpty {
                return host
            }
            #if targetEnvironment(simulator)
            return "http://127.0.0.1:8000"
            #else
            return "https://robot-sussex-fee-positioning.trycloudflare.com"
            #endif
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: serverHostKey) }
    }

    static var fallbackServerHosts: [String] {
        #if targetEnvironment(simulator)
        return ["http://127.0.0.1:8000", "http://localhost:8000"]
        #else
        return [
            "https://robot-sussex-fee-positioning.trycloudflare.com",
            "http://Ashishs-MacBook-Air.local:8000",
            "http://10.10.107.2:8000",
            "http://192.168.1.35:8000",
        ]
        #endif
    }

    static var userDisplayName: String {
        get { UserDefaults.standard.string(forKey: userDisplayNameKey) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: userDisplayNameKey) }
    }

    static var currentOwnerDisplayName: String {
        let trimmed = userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Me" : trimmed
    }

    static var userEmail: String {
        get { UserDefaults.standard.string(forKey: userEmailKey) ?? "you@meetree.app" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: userEmailKey) }
    }

    static var userRole: String {
        get { UserDefaults.standard.string(forKey: userRoleKey) ?? "Meetree · Connected Memory" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: userRoleKey) }
    }

    static var siriEnabled: Bool {
        get { UserDefaults.standard.object(forKey: siriEnabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: siriEnabledKey) }
    }

    static var autoTranscribe: Bool {
        get { UserDefaults.standard.object(forKey: autoTranscribeKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoTranscribeKey) }
    }

    static var smartHighlights: Bool {
        get { UserDefaults.standard.object(forKey: smartHighlightsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: smartHighlightsKey) }
    }

    static var hapticBookmarks: Bool {
        get { UserDefaults.standard.object(forKey: hapticBookmarksKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: hapticBookmarksKey) }
    }

    static var notificationsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: notificationsEnabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: notificationsEnabledKey) }
    }

    static var privacyMode: String {
        get { UserDefaults.standard.string(forKey: privacyModeKey) ?? "Cloud-based" }
        set { UserDefaults.standard.set(newValue, forKey: privacyModeKey) }
    }

    static var watchSyncEnabled: Bool {
        get { UserDefaults.standard.object(forKey: watchSyncKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: watchSyncKey) }
    }

    static var watchPaired: Bool {
        get { UserDefaults.standard.object(forKey: watchPairedKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: watchPairedKey) }
    }

    static var speechLanguage: SpeechLanguageChoice {
        get {
            if let raw = UserDefaults.standard.string(forKey: speechLanguageKey),
               let val = SpeechLanguageChoice(rawValue: raw) {
                return val
            }
            return .auto
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: speechLanguageKey) }
    }

    static var hasCompletedFirstLaunchConsent: Bool {
        get { UserDefaults.standard.bool(forKey: hasSeenFirstLaunchKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasSeenFirstLaunchKey) }
    }

    static var sessionConsentRemembered: Bool {
        get { UserDefaults.standard.bool(forKey: sessionConsentConfirmedKey) }
        set { UserDefaults.standard.set(newValue, forKey: sessionConsentConfirmedKey) }
    }

    static var appLockEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: appLockEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: appLockEnabledKey) }
    }

    static var speakerLabellingEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: speakerLabellingKey) }
        set { UserDefaults.standard.set(newValue, forKey: speakerLabellingKey) }
    }

    static var debugTranscriptionEngine: TranscriptionEngineChoice {
        get {
            #if DEBUG
            if let raw = UserDefaults.standard.string(forKey: debugEngineKey),
               let val = TranscriptionEngineChoice(rawValue: raw) {
                return val
            }
            #endif
            return .gemini
        }
        set {
            #if DEBUG
            UserDefaults.standard.set(newValue.rawValue, forKey: debugEngineKey)
            #endif
        }
    }

    static var debugDemoDataEnabled: Bool {
        get {
            #if DEBUG
            return UserDefaults.standard.bool(forKey: debugDemoDataKey)
            #else
            return false
            #endif
        }
        set {
            #if DEBUG
            UserDefaults.standard.set(newValue, forKey: debugDemoDataKey)
            #endif
        }
    }
}

#if DEBUG
@MainActor
enum EasePreviewData {
    static let container: ModelContainer = {
        let schema = Schema([
            MeetingGroup.self,
            Meeting.self,
            ActionItemRecord.self,
            AttachmentRecord.self,
            ShareLinkRecord.self,
            ConsentLogRecord.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let launchGroup = MeetingGroup(
            id: "preview_group_1",
            name: "Product Launch Sync",
            summary: "Continuous context for weekly Hinglish product sprints, beta feedback, and iOS release prep.",
            decisions: [
                "Use Gemini by default for fast EN/HI/Hinglish transcription",
                "Keep SwiftData local on device for privacy and speed"
            ],
            openQuestions: [
                "How does noisy cafe audio perform with 4 speakers?"
            ],
            commitments: [
                "Run 2 real Hinglish meetings before Friday",
                "Verify Siri Start Recording on iPhone"
            ],
            keyNames: ["Ashish", "Sahil", "Priya"]
        )

        let designGroup = MeetingGroup(
            id: "preview_group_2",
            name: "Client Design Review",
            summary: "Visual polish, bluish Sapphire Liquid Glass UI, and Calendar integration milestones.",
            decisions: ["Standardize on Sapphire & Slate palette"],
            openQuestions: ["Need final approval on dark mode card contrast"],
            commitments: ["Share TestFlight build with pilot users"],
            keyNames: ["Rohan", "Meera"]
        )

        let m1 = Meeting(
            id: "preview_meeting_1",
            title: "Sprint Review: Hinglish Memory & Siri Flow",
            domain: "Startup",
            createdAt: Date().addingTimeInterval(-3600 * 4),
            durationMs: 420_000,
            processingStatus: "completed",
            transcriptionEngineUsed: "gemini",
            speakerLabellingEnabled: true,
            isReviewed: true,
            isDemoData: true,
            summary: "Team ne Hinglish meeting capture aur continuous memory pipeline review kiya. Gemini transcription speed aur Siri hands-free recording flow finalize kiye gaye.",
            brief60_90s: "Last Product Launch Sync mein team ne decide kiya ki Gemini ko default engine rakhenge taaki Hinglish accuracy aur speed fast rahe, aur Siri Start Recording intent ko Profile mein surface karenge.",
            typedNotes: "Follow up on noisy room threshold next week.",
            participants: [
                ParticipantContact(name: "Ashish", email: "ashish@example.com"),
                ParticipantContact(name: "Sahil"),
                ParticipantContact(name: "Priya")
            ]
        )
        m1.group = launchGroup
        m1.speakerMappings = ["Speaker 1": "Ashish", "Speaker 2": "Sahil"]
        m1.keyPoints = [
            "Hinglish mixed transcripts bina translation ke verbatim save honge",
            "Minutes tab ke saath full timestamped Transcript tab add hoga",
            "Connected Groups card visually standalone meetings se distinct honge"
        ]
        m1.decisions = [
            DecisionDTO(
                text: "Keep Gemini default for transcription & extraction",
                evidence: "Gemini pe Hinglish aur speed dono best aa rahi hai, wahi default rakhte hain.",
                time_ms: 48_000,
                uncertain: false
            ),
            DecisionDTO(
                text: "Corner-aligned Liquid Glass tabs with matching Record button",
                evidence: "Tab bar ko left corner aur Record button right corner me exact same height par rakhna hai.",
                time_ms: 132_000,
                uncertain: false
            )
        ]
        m1.openQuestions = [
            OpenQuestionDTO(
                text: "Does Apple Calendar auto-sync after iOS Settings toggle?",
                evidence: "Settings se permission dene ke baad reload smoothly hona chahiye.",
                time_ms: 210_000,
                uncertain: false
            )
        ]
        m1.dependencies = [
            DependencyDTO(
                waiting_person: "Ashish",
                blocking_person: "Sahil",
                description: "Physical iPhone testing of Siri phrase detection",
                evidence: "Sahil phone par Siri test karke confirm karega.",
                time_ms: 275_000,
                uncertain: false
            )
        ]
        m1.connections = [
            ConnectionDTO(
                type: "UPDATES",
                with_meeting_id: "preview_meeting_2",
                note: "Expanded MoM screen with full verbatim Transcript reader and audio playback.",
                evidence: "Minutes ke saath ab full transcript view bhi chahiye.",
                time_ms: 165_000
            )
        ]
        m1.segments = [
            TranscriptSegmentDTO(
                speaker_label: "Speaker 1",
                start_ms: 12_000,
                end_ms: 28_000,
                text: "Aaj hum minutes format aur Hinglish transcription latency review kar rahe hain."
            ),
            TranscriptSegmentDTO(
                speaker_label: "Speaker 2",
                start_ms: 30_000,
                end_ms: 52_000,
                text: "Gemini pe Hinglish aur speed dono best aa rahi hai, wahi default rakhte hain."
            ),
            TranscriptSegmentDTO(
                speaker_label: "Speaker 1",
                start_ms: 55_000,
                end_ms: 78_000,
                text: "Great, aur MoM screen par transcript tab bhi clearly accessible hona chahiye."
            )
        ]
        m1.evalMetrics = EvalRunMetricsDTO(
            job_id: "job_preview_01",
            transcription_engine: "gemini",
            model_name: "gemini-3.5-flash-lite",
            stt_latency_ms: 2450,
            extraction_latency_ms: 1980,
            total_latency_ms: 4430,
            input_tokens: 1840,
            output_tokens: 620,
            estimated_cost_usd: 0.0004,
            validation_errors: [],
            stages: [
                StageMetricsDTO(stage: "stt", model_name: "gemini-3.5-transcribe", input_tokens: 900, output_tokens: 310, latency_ms: 2450, estimated_cost_usd: 0.0002),
                StageMetricsDTO(stage: "extract", model_name: "gemini-3.5-flash-lite", input_tokens: 940, output_tokens: 310, latency_ms: 1980, estimated_cost_usd: 0.0002)
            ]
        )

        let a1 = ActionItemRecord(
            text: "Test Siri hands-free recording on physical iPhone",
            evidence: "Siri ke through start karke verify karna hai",
            timeMs: 190_000,
            status: "open",
            uncertain: false
        )
        a1.meeting = m1
        let a2 = ActionItemRecord(
            text: "Polish bluish Sapphire theme across cards",
            evidence: "UI ko thoda bluish side leke jaana hai",
            timeMs: 95_000,
            status: "done",
            uncertain: false
        )
        a2.meeting = m1
        m1.actionItems = [a1, a2]

        let share1 = ShareLinkRecord(
            token: "preview_share_tok_1234",
            shareURLString: "http://192.168.1.35:8000/p/preview_share_tok_1234#demoKeyFragment",
            expiresAt: Date().addingTimeInterval(86400 * 6),
            asOf: Date().addingTimeInterval(-1800)
        )
        share1.meeting = m1
        m1.shareLinks = [share1]

        let m2 = Meeting(
            id: "preview_meeting_2",
            title: "Onboarding & Consent Flow Walkthrough",
            domain: "General",
            createdAt: Date().addingTimeInterval(-86400),
            durationMs: 260_000,
            processingStatus: "completed",
            transcriptionEngineUsed: "gemini",
            isReviewed: false,
            isDemoData: true,
            summary: "Walked through first-launch consent, calendar connect banner, and standalone meeting linking suggestions.",
            brief60_90s: "Quick walkthrough of first-launch consent and calendar connection flow.",
            participants: [ParticipantContact(name: "Rohan"), ParticipantContact(name: "Meera")]
        )
        m2.aiSuggestedGroupId = launchGroup.id
        m2.aiSuggestionReason = "Mentions the same sprint UI and consent flow goals as Product Launch Sync."
        let a3 = ActionItemRecord(
            text: "Review Calendar event reminder offsets",
            evidence: "15 minute pehle reminder set rakhenge",
            timeMs: 85_000,
            status: "open",
            uncertain: false
        )
        a3.meeting = m2
        m2.actionItems = [a3]

        let m3 = Meeting(
            id: "preview_meeting_3",
            title: "Client Pitch Preparation",
            domain: "Consulting",
            createdAt: Date().addingTimeInterval(-1800),
            durationMs: 120_000,
            processingStatus: "extracting",
            transcriptionEngineUsed: "gemini",
            isReviewed: false,
            isDemoData: true,
            summary: ""
        )
        m3.group = designGroup

        context.insert(launchGroup)
        context.insert(designGroup)
        context.insert(m1)
        context.insert(m2)
        context.insert(m3)
        context.insert(a1)
        context.insert(a2)
        context.insert(a3)
        context.insert(share1)
        try? context.save()
        return container
    }()

    static var sampleGroup: MeetingGroup {
        let desc = FetchDescriptor<MeetingGroup>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        return (try? container.mainContext.fetch(desc).first) ?? MeetingGroup(name: "Sample Group")
    }

    static var sampleMeeting: Meeting {
        let desc = FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let list = (try? container.mainContext.fetch(desc)) ?? []
        return list.first(where: { $0.processingStatus == "completed" }) ?? Meeting(title: "Sample Meeting", processingStatus: "completed")
    }

    static var processingMeeting: Meeting {
        let desc = FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let list = (try? container.mainContext.fetch(desc)) ?? []
        return list.first(where: { $0.processingStatus == "extracting" }) ?? Meeting(title: "Live Processing Meeting", processingStatus: "extracting")
    }
}
#endif

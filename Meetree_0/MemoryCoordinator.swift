import Foundation
import SwiftData

@MainActor
enum MemoryCoordinator {
    static func linkMeeting(_ meeting: Meeting, to group: MeetingGroup, context: ModelContext) {
        meeting.group = group
        meeting.aiSuggestedGroupId = nil
        meeting.aiSuggestionReason = nil
        if group.summary.isEmpty && !meeting.summary.isEmpty {
            group.summary = meeting.summary
        }
        if !meeting.decisions.isEmpty {
            var decs = group.decisions
            for d in meeting.decisions where !decs.contains(d.text) {
                decs.append(d.text)
            }
            group.decisions = Array(decs.suffix(8))
        }
        if !meeting.openQuestions.isEmpty {
            var qs = group.openQuestions
            for q in meeting.openQuestions where !qs.contains(q.text) {
                qs.append(q.text)
            }
            group.openQuestions = Array(qs.suffix(8))
        }
        group.updatedAt = Date()
        try? context.save()
    }

    @discardableResult
    static func linkMeetingsIntoNewGroup(
        first: Meeting,
        second: Meeting,
        groupName: String,
        context: ModelContext
    ) -> MeetingGroup {
        let trimmed = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? (second.suggestedGroupName ?? "\(first.title) Series") : trimmed
        let group = MeetingGroup(
            name: name,
            summary: second.summary.isEmpty ? first.summary : second.summary,
            decisions: (first.decisions + second.decisions).map(\.text),
            openQuestions: (first.openQuestions + second.openQuestions).map(\.text),
            commitments: second.actionItems.map(\.text),
            keyNames: Array(Set((first.participants + second.participants).map(\.name)))
        )
        context.insert(group)
        first.group = group
        second.group = group
        second.aiSuggestedGroupId = nil
        second.aiSuggestionReason = nil
        try? context.save()
        return group
    }

    static func unlinkMeeting(_ meeting: Meeting, context: ModelContext) {
        let oldGroup = meeting.group
        meeting.group = nil
        meeting.connections = []
        oldGroup?.updatedAt = Date()
        try? context.save()
    }

    static func relinkMeeting(_ meeting: Meeting, to newGroup: MeetingGroup, context: ModelContext) {
        unlinkMeeting(meeting, context: context)
        linkMeeting(meeting, to: newGroup, context: context)
    }

    /// Handles "This is wrong" corrections: updates the local MoM AND updates the linked group's running brief.
    static func applyCorrection(
        meeting: Meeting,
        itemType: String,
        originalText: String,
        correctedText: String,
        context: ModelContext
    ) async throws {
        let cleaned = correctedText.trimmingCharacters(in: .whitespacesAndNewlines)

        switch itemType {
        case "decision":
            var list = meeting.decisions
            if let idx = list.firstIndex(where: { $0.text == originalText }) {
                if cleaned.isEmpty {
                    list.remove(at: idx)
                } else {
                    list[idx] = DecisionDTO(
                        text: cleaned,
                        evidence: list[idx].evidence,
                        time_ms: list[idx].time_ms,
                        uncertain: false
                    )
                }
                meeting.decisions = list
            }
        case "open_question":
            var list = meeting.openQuestions
            if let idx = list.firstIndex(where: { $0.text == originalText }) {
                if cleaned.isEmpty {
                    list.remove(at: idx)
                } else {
                    list[idx] = OpenQuestionDTO(
                        text: cleaned,
                        evidence: list[idx].evidence,
                        time_ms: list[idx].time_ms,
                        uncertain: false
                    )
                }
                meeting.openQuestions = list
            }
        case "key_point":
            var list = meeting.keyPoints
            if let idx = list.firstIndex(where: { $0 == originalText }) {
                if cleaned.isEmpty {
                    list.remove(at: idx)
                } else {
                    list[idx] = cleaned
                }
                meeting.keyPoints = list
            }
        case "dependency":
            var list = meeting.dependencies
            if let idx = list.firstIndex(where: { $0.description == originalText }) {
                if cleaned.isEmpty {
                    list.remove(at: idx)
                } else {
                    let old = list[idx]
                    list[idx] = DependencyDTO(
                        waiting_person: old.waiting_person,
                        blocking_person: old.blocking_person,
                        description: cleaned,
                        evidence: old.evidence,
                        time_ms: old.time_ms,
                        uncertain: false
                    )
                }
                meeting.dependencies = list
            }
        case "summary":
            if !cleaned.isEmpty {
                meeting.summary = cleaned
            }
        default:
            break
        }

        if let group = meeting.group {
            // Update local brief immediately if server is unreachable, or revise via backend
            let currentBrief = group.toRunningBriefDTO()
            let updatedBrief = try await BackendClient.shared.reviseGroupBrief(
                groupId: group.id,
                groupName: group.name,
                currentBrief: currentBrief,
                correctedItemType: itemType,
                originalText: originalText,
                correctedText: cleaned.isEmpty ? "(Removed as incorrect)" : cleaned,
                meetingTitle: meeting.title
            )
            group.applyRunningBrief(updatedBrief)
        }

        try? context.save()
    }
}

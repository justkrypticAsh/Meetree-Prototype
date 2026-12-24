import SwiftData
import SwiftUI

@MainActor
enum MeetingStoreActions {
    static func deleteMeeting(_ meeting: Meeting, context: ModelContext) {
        if let audioURL = meeting.audioURL {
            try? FileManager.default.removeItem(at: audioURL)
        }
        for att in meeting.attachments {
            try? FileManager.default.removeItem(at: att.fileURL)
        }
        context.delete(meeting)
        try? context.save()
        EaseHaptics.tap()
    }

    static func renameMeeting(_ meeting: Meeting, to newName: String, context: ModelContext) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        meeting.title = trimmed
        try? context.save()
        EaseHaptics.done()
    }
}

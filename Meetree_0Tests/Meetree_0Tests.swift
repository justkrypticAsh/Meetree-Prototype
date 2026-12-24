import SwiftData
import XCTest
@testable import Meetree_0

final class EaseUnitTests: XCTestCase {
    func testShareCryptoRoundTripAndTamperRejection() throws {
        struct Payload: Codable, Equatable {
            let title: String
            let summary: String
        }
        let original = Payload(title: "Sprint Sync", summary: "Hinglish test summary.")
        let encrypted = try ShareCryptoService.encryptJSON(original)
        XCTAssertFalse(encrypted.keyBase64Url.isEmpty)
        XCTAssertFalse(encrypted.nonceBase64Url.isEmpty)
        XCTAssertFalse(encrypted.ciphertextBase64Url.isEmpty)

        let decryptedData = try ShareCryptoService.decryptData(
            ciphertextBase64Url: encrypted.ciphertextBase64Url,
            nonceBase64Url: encrypted.nonceBase64Url,
            keyBase64Url: encrypted.keyBase64Url
        )
        let decoded = try JSONDecoder().decode(Payload.self, from: decryptedData)
        XCTAssertEqual(decoded, original)

        // Tampered key must fail decryption
        XCTAssertThrowsError(
            try ShareCryptoService.decryptData(
                ciphertextBase64Url: encrypted.ciphertextBase64Url,
                nonceBase64Url: encrypted.nonceBase64Url,
                keyBase64Url: ShareCryptoService.base64UrlEncode(Data(repeating: 0, count: 32))
            )
        )
    }

    @MainActor
    func testRunningBriefUpdateAndLinkingUnlinking() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: MeetingGroup.self, Meeting.self, ActionItemRecord.self,
            AttachmentRecord.self, ShareLinkRecord.self, ConsentLogRecord.self,
            configurations: config
        )
        let context = container.mainContext

        let m1 = Meeting(title: "M1", processingStatus: "completed", summary: "First summary")
        let m2 = Meeting(title: "M2", processingStatus: "completed", summary: "Second summary")
        context.insert(m1)
        context.insert(m2)

        let group = MemoryCoordinator.linkMeetingsIntoNewGroup(
            first: m1,
            second: m2,
            groupName: "Q2 Series",
            context: context
        )
        XCTAssertEqual(m1.group?.id, group.id)
        XCTAssertEqual(m2.group?.id, group.id)

        let updatedBrief = RunningBriefDTO(
            group_id: group.id,
            group_name: "Q2 Series",
            summary: "Updated running brief.",
            decisions: ["Ship iOS 26 build"],
            open_questions: ["Hindi latency?"],
            commitments: ["Run field eval"],
            key_names: ["Ashish", "Sahil"],
            updated_at: Date().ISO8601Format()
        )
        group.applyRunningBrief(updatedBrief)
        XCTAssertEqual(group.summary, "Updated running brief.")
        XCTAssertEqual(group.decisions, ["Ship iOS 26 build"])

        MemoryCoordinator.unlinkMeeting(m2, context: context)
        XCTAssertNil(m2.group)
        XCTAssertTrue(m2.connections.isEmpty)

        let group2 = MeetingGroup(name: "Architecture")
        context.insert(group2)
        MemoryCoordinator.relinkMeeting(m2, to: group2, context: context)
        XCTAssertEqual(m2.group?.id, group2.id)
    }

    @MainActor
    func testConsentGateLoggingAndSessionRemember() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: MeetingGroup.self, Meeting.self, ActionItemRecord.self,
            AttachmentRecord.self, ShareLinkRecord.self, ConsentLogRecord.self,
            configurations: config
        )
        let context = container.mainContext

        AppSettings.sessionConsentRemembered = false
        XCTAssertFalse(AppSettings.sessionConsentRemembered)

        let log = ConsentLogRecord(meetingId: "m_test_1")
        context.insert(log)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<ConsentLogRecord>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched[0].confirmedText, "I've told the participants")
    }
}

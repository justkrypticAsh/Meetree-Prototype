import ActivityKit
import Foundation

struct EaseRecordingAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var elapsedSeconds: Int
        var isPaused: Bool
        var groupName: String?
    }

    var meetingTitle: String
    var startDate: Date
}

import ActivityKit
import Combine
import Foundation

@MainActor
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()
    private var currentActivity: Activity<EaseRecordingAttributes>?

    private init() {}

    func start(meetingTitle: String, groupName: String?) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()
        let attrs = EaseRecordingAttributes(meetingTitle: meetingTitle, startDate: Date())
        let state = EaseRecordingAttributes.ContentState(elapsedSeconds: 0, isPaused: false, groupName: groupName)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60 * 60 * 4))
        currentActivity = try? Activity.request(attributes: attrs, content: content, pushType: nil)
    }

    func update(elapsedSeconds: Int, isPaused: Bool, groupName: String?) {
        guard let activity = currentActivity else { return }
        let state = EaseRecordingAttributes.ContentState(
            elapsedSeconds: elapsedSeconds,
            isPaused: isPaused,
            groupName: groupName
        )
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60 * 60 * 4))
        Task {
            await activity.update(content)
        }
    }

    func end() {
        guard let activity = currentActivity else { return }
        let finalState = activity.content.state
        let content = ActivityContent(state: finalState, staleDate: nil)
        Task {
            await activity.end(content, dismissalPolicy: .immediate)
        }
        currentActivity = nil
    }
}

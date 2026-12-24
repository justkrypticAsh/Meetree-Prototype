import AppIntents
import Combine
import Foundation
import SwiftUI

@MainActor
final class RecordingIntentCoordinator: ObservableObject {
    static let shared = RecordingIntentCoordinator()
    @Published var pendingStartFromIntent = false
    private init() {}

    func triggerStartFromIntent() {
        pendingStartFromIntent = true
    }
}

struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Recording Meeting"
    static var description = IntentDescription("Opens Meetree and starts recording an in-person meeting.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        RecordingIntentCoordinator.shared.triggerStartFromIntent()
        return .result(dialog: "Starting your meeting recording in Meetree.")
    }
}

struct EaseShortcutsProvider: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .navy }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "Start recording in \(.applicationName)",
                "Record a meeting in \(.applicationName)",
                "Record meeting with \(.applicationName)",
                "Start meeting in \(.applicationName)",
            ],
            shortTitle: "Start Recording",
            systemImageName: "mic.fill"
        )
    }
}

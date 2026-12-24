import SwiftUI
import SwiftData

@main
struct EaseApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var appLock = AppLockService.shared

    init() {
        EaseShortcutsProvider.updateAppShortcutParameters()
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            MeetingGroup.self,
            Meeting.self,
            ActionItemRecord.self,
            AttachmentRecord.self,
            ShareLinkRecord.self,
            ConsentLogRecord.self,
        ])
        let storeURL = DataProtectionService.storeDirectoryURL().appendingPathComponent("meetree_v2.sqlite")
        #if PAID_APPLE_DEV
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .private("iCloud.com.ashishkumarsharma.meetree")
        )
        #else
        // Free personal team: SwiftData runs local-only without iCloud/CloudKit entitlement.
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        #endif

        do {
            let container = try ModelContainer(for: schema, configurations: [modelConfiguration])
            DataProtectionService.protectFile(storeURL, excludeFromBackup: false)
            return container
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        appLock.lockIfEnabled()
                    }
                }
        }
        .modelContainer(sharedModelContainer)
    }
}

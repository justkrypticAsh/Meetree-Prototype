import SwiftData
import SwiftUI

enum EaseRoute: Hashable {
    case meetings
    case calendar
    case profile
    case watch
    case shortcuts
    case settings
    case sharedLinks
    case chat(initialQuery: String?)
    case allActionItems
    case taskDetail(meetingId: String, actionId: String)
    case meetingMoM(Meeting)
    case processing(Meeting)
    case groupOverview(MeetingGroup)
    case actionItems(Meeting)

    static func == (lhs: EaseRoute, rhs: EaseRoute) -> Bool {
        switch (lhs, rhs) {
        case (.meetings, .meetings),
             (.calendar, .calendar),
             (.profile, .profile),
             (.watch, .watch),
             (.shortcuts, .shortcuts),
             (.settings, .settings),
             (.sharedLinks, .sharedLinks),
             (.allActionItems, .allActionItems):
            return true
        case (.chat(let a), .chat(let b)):
            return a == b
        case (.taskDetail(let mA, let aA), .taskDetail(let mB, let aB)):
            return mA == mB && aA == aB
        case (.meetingMoM(let a), .meetingMoM(let b)): return a.id == b.id
        case (.processing(let a), .processing(let b)): return a.id == b.id
        case (.groupOverview(let a), .groupOverview(let b)): return a.id == b.id
        case (.actionItems(let a), .actionItems(let b)): return a.id == b.id
        default: return false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .meetings: hasher.combine(10)
        case .calendar: hasher.combine(11)
        case .profile: hasher.combine(12)
        case .watch: hasher.combine(13)
        case .shortcuts: hasher.combine(19)
        case .settings: hasher.combine(14)
        case .sharedLinks: hasher.combine(15)
        case .allActionItems: hasher.combine(16)
        case .chat(let q):
            hasher.combine(17); hasher.combine(q)
        case .taskDetail(let mid, let aid):
            hasher.combine(18); hasher.combine(mid); hasher.combine(aid)
        case .meetingMoM(let m):
            hasher.combine(0); hasher.combine(m.id)
        case .processing(let m):
            hasher.combine(1); hasher.combine(m.id)
        case .groupOverview(let g):
            hasher.combine(2); hasher.combine(g.id)
        case .actionItems(let m):
            hasher.combine(3); hasher.combine(m.id)
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var appLock = AppLockService.shared
    @StateObject private var intentCoordinator = RecordingIntentCoordinator.shared
    @StateObject private var recorder = AudioRecorderService.shared

    @State private var path = NavigationPath()

    @State private var showSplash = true
    @State private var showFirstLaunch = !AppSettings.hasCompletedFirstLaunchConsent
    @State private var showConsentGate = false
    @State private var pendingRecordingMeeting: Meeting?
    @State private var activeRecordingMeeting: Meeting?
    @State private var activeProcessingMeeting: Meeting?

    var body: some View {
        ZStack {
            if showSplash {
                LaunchSplashView {
                    showSplash = false
                }
                .transition(.opacity)
                .zIndex(50)
            } else if showFirstLaunch {
                OnboardingView {
                    withAnimation(EaseTokens.springAnimation) {
                        showFirstLaunch = false
                    }
                }
                .transition(.opacity)
                .zIndex(40)
            } else {
                DeskView(
                    path: $path,
                    onStartRecordingFromEvent: { title, participants, group, eventId in
                        startMeeting(title: title, participants: participants, group: group, eventId: eventId)
                    },
                    onStartQuickRecording: {
                        startMeeting(title: nil, participants: [], group: nil, eventId: nil)
                    },
                    onStartCreatedMeeting: { meeting in
                        triggerConsentThenRecord(meeting: meeting)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }

            if appLock.isLocked && !showSplash {
                AmbientCanvas()
                    .overlay {
                        VStack(spacing: 16) {
                            MeetreeMascotView(pose: .paused, size: 96, style: .float)
                            Text("Meetree Locked")
                                .font(.title2.bold())
                                .foregroundStyle(EaseTokens.ink)
                            Button("Unlock with Face ID / Passcode") {
                                Task { await appLock.unlock() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(EaseTokens.coral)
                        }
                    }
                    .zIndex(60)
            }
        }
        .tint(EaseTokens.coral)
        .sheet(isPresented: $showConsentGate) {
            ConsentGateSheet { _ in
                if let m = pendingRecordingMeeting {
                    logConsentAndBegin(m)
                }
            }
        }
        .fullScreenCover(item: $activeRecordingMeeting) { meeting in
            RecordingSessionView(meeting: meeting) { submitted in
                activeProcessingMeeting = submitted
            }
        }
        .sheet(item: $activeProcessingMeeting) { meeting in
            NavigationStack {
                ProcessingStatusView(meeting: meeting) { completed in
                    activeProcessingMeeting = nil
                    openCompletedMeeting(completed)
                }
                .navigationTitle("Processing")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Background") { activeProcessingMeeting = nil }
                    }
                }
            }
        }
        .onAppear {
            consumePendingSiriIntent()
        }
        .onChange(of: intentCoordinator.pendingStartFromIntent) { _, triggered in
            if triggered {
                consumePendingSiriIntent()
            }
        }
        .onOpenURL { url in
            guard (url.scheme == "meetree" || url.scheme == "ease"), url.host == "recording" else { return }
            if url.path == "/toggle-pause" {
                if recorder.isPaused {
                    recorder.resumeRecording()
                } else {
                    recorder.pauseRecording()
                }
                LiveActivityManager.shared.update(
                    elapsedSeconds: recorder.durationSeconds,
                    isPaused: recorder.isPaused,
                    groupName: activeRecordingMeeting?.group?.name
                )
            } else if url.path == "/stop", let m = activeRecordingMeeting {
                let dur = recorder.durationSeconds * 1000
                _ = recorder.stopRecording()
                LiveActivityManager.shared.end()
                m.durationMs = dur
                try? modelContext.save()
                activeRecordingMeeting = nil
                activeProcessingMeeting = m
                Task {
                    await BackgroundJobCoordinator.shared.submitAndTrackMeeting(meeting: m, modelContext: modelContext)
                }
            }
        }
        .task {
            consumePendingSiriIntent()
            WatchConnectivityManager.shared.onRemoteStartRequested = { [self] in
                guard AppSettings.sessionConsentRemembered else {
                    return .failure(NSError(domain: "Meetree.Watch", code: 1, userInfo: [NSLocalizedDescriptionKey: "Confirm participant consent on iPhone first."]))
                }
                if activeRecordingMeeting == nil {
                    startMeeting(title: nil, participants: [], group: nil, eventId: nil)
                }
                return .success(())
            }
            WatchConnectivityManager.shared.onRemoteStopRequested = { [self] in
                if let m = activeRecordingMeeting {
                    let dur = recorder.durationSeconds * 1000
                    _ = recorder.stopRecording()
                    LiveActivityManager.shared.end()
                    m.durationMs = dur
                    try? modelContext.save()
                    activeRecordingMeeting = nil
                    activeProcessingMeeting = m
                    Task {
                        await BackgroundJobCoordinator.shared.submitAndTrackMeeting(meeting: m, modelContext: modelContext)
                    }
                }
            }
        }
    }

    private func consumePendingSiriIntent() {
        guard intentCoordinator.pendingStartFromIntent else { return }
        intentCoordinator.pendingStartFromIntent = false
        showSplash = false
        showFirstLaunch = false
        AppSettings.hasCompletedFirstLaunchConsent = true
        if activeRecordingMeeting == nil {
            startMeeting(title: nil, participants: [], group: nil, eventId: nil)
        }
    }

    private func openCompletedMeeting(_ meeting: Meeting) {
        path.append(EaseRoute.meetingMoM(meeting))
    }

    private func startMeeting(
        title: String?,
        participants: [ParticipantContact],
        group: MeetingGroup?,
        eventId: String?
    ) {
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let meeting = Meeting(
            title: (cleanTitle?.isEmpty == false) ? cleanTitle! : "New Meeting",
            calendarEventIdentifier: eventId,
            processingStatus: "recording",
            transcriptionEngineUsed: AppSettings.debugTranscriptionEngine.rawValue,
            speakerLabellingEnabled: AppSettings.speakerLabellingEnabled,
            participants: participants
        )
        meeting.group = group
        modelContext.insert(meeting)
        try? modelContext.save()
        triggerConsentThenRecord(meeting: meeting)
    }

    private func triggerConsentThenRecord(meeting: Meeting) {
        if AppSettings.sessionConsentRemembered {
            logConsentAndBegin(meeting)
        } else {
            pendingRecordingMeeting = meeting
            showConsentGate = true
        }
    }

    private func logConsentAndBegin(_ meeting: Meeting) {
        let log = ConsentLogRecord(meetingId: meeting.id)
        modelContext.insert(log)
        try? modelContext.save()
        pendingRecordingMeeting = nil
        activeRecordingMeeting = meeting
        Task {
            await BackgroundJobCoordinator.shared.requestNotificationPermission()
        }
    }
}

#if DEBUG
#Preview("Main Flow") {
    ContentView()
        .modelContainer(EasePreviewData.container)
}
#endif

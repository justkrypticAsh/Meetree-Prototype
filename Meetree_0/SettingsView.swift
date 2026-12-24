import SwiftData
import SwiftUI

private enum SettingsPrivacyChoice: String, CaseIterable, Identifiable {
    case cloud = "Cloud-based"
    case onDevice = "On-device"
    var id: String { rawValue }
}

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var backend = BackendClient.shared
    @StateObject private var ek = EventKitService.shared

    @State private var privacyChoice: SettingsPrivacyChoice = AppSettings.privacyMode == "On-device" ? .onDevice : .cloud
    @State private var autoTranscribe = AppSettings.autoTranscribe
    @State private var smartHighlights = AppSettings.smartHighlights
    @State private var hapticBookmarks = AppSettings.hapticBookmarks
    @State private var notificationsEnabled = AppSettings.notificationsEnabled
    @State private var speechLanguage = AppSettings.speechLanguage
    @State private var appLockEnabled = AppSettings.appLockEnabled
    @State private var speakerLabelling = AppSettings.speakerLabellingEnabled
    @State private var serverHost = AppSettings.serverHost

    @State private var connectionMessage: String?
    @State private var connectionSuccess = false
    @State private var geminiConfiguredOnServer: Bool?
    @State private var isTesting = false
    @State private var showPrivacySheet = false
    @State private var showReplayAlert = false
    @State private var trackerMessage: String?

    @Namespace private var privacyNS

    #if DEBUG
    @State private var selectedEngine = AppSettings.debugTranscriptionEngine
    @State private var demoDataEnabled = AppSettings.debugDemoDataEnabled
    #endif

    var body: some View {
        List {
            privacySection
            captureSection
            notificationsSection
            serverSection
            #if DEBUG
            developerSection
            #endif
            appSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(EaseTokens.bg.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            ek.refreshStatuses()
            pingBackend()
        }
        .alert("App Intro Reset", isPresented: $showReplayAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The onboarding intro will show the next time you open Meetree.")
        }
        .sheet(isPresented: $showPrivacySheet) {
            privacyNoticeSheet
        }
    }

    // MARK: - Sections
    private var privacySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                privacyPickerPill

                VStack(alignment: .leading, spacing: 6) {
                    Label(
                        privacyChoice == .cloud ? "How Cloud-based works" : "How On-device works",
                        systemImage: "info.circle.fill"
                    )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(EaseTokens.coralDeep)

                    Text(
                        privacyChoice == .cloud
                            ? "Audio and transcripts are processed by Google Gemini (not end-to-end encrypted during inference) and hard-deleted right after sync."
                            : "Transcription prefers Apple's on-device engine where supported; AI minutes extraction still uses Gemini when online."
                    )
                    .font(.caption)
                    .lineSpacing(3)
                    .foregroundStyle(EaseTokens.inkSecondary)
                }
                .padding(.top, 2)

                Button {
                    showPrivacySheet = true
                } label: {
                    HStack {
                        Text("Read Full Privacy Notice")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(EaseTokens.coralDeep)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(EaseTokens.inkTertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 6)
        } header: {
            Text("Privacy & AI Processing")
        }
    }

    private var privacyPickerPill: some View {
        HStack(spacing: 4) {
            ForEach(SettingsPrivacyChoice.allCases) { mode in
                privacyOptionButton(for: mode)
            }
        }
        .padding(4)
        .background(EaseTokens.surfaceMuted)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func privacyOptionButton(for mode: SettingsPrivacyChoice) -> some View {
        let active = (privacyChoice == mode)
        return Button {
            EaseHaptics.tap()
            withAnimation(EaseTokens.springAnimation) {
                privacyChoice = mode
                AppSettings.privacyMode = mode.rawValue
                #if DEBUG
                let engine: TranscriptionEngineChoice = (mode == .onDevice) ? .appleSpeechAnalyzer : .gemini
                selectedEngine = engine
                AppSettings.debugTranscriptionEngine = engine
                #endif
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: mode == .cloud ? "icloud.fill" : "iphone")
                    .font(.caption.weight(.semibold))
                Text(mode.rawValue)
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(active ? EaseTokens.ink : EaseTokens.inkSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(EaseTokens.surface)
                        .shadow(color: Color.black.opacity(0.08), radius: 4, y: 1)
                        .matchedGeometryEffect(id: "settingsPrivacy", in: privacyNS)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var captureSection: some View {
        Section("Capture & Transcription") {
            SettingsToggleRow(
                icon: "waveform",
                iconColor: .orange,
                title: "Auto-Transcribe",
                isOn: $autoTranscribe
            )
            .onChange(of: autoTranscribe) { _, val in
                AppSettings.autoTranscribe = val
            }

            SettingsToggleRow(
                icon: "sparkles",
                iconColor: .purple,
                title: "Smart Highlights",
                isOn: $smartHighlights
            )
            .onChange(of: smartHighlights) { _, val in
                AppSettings.smartHighlights = val
            }

            SettingsToggleRow(
                icon: "bookmark.fill",
                iconColor: .indigo,
                title: "Haptic Bookmarks",
                isOn: $hapticBookmarks
            )
            .onChange(of: hapticBookmarks) { _, val in
                AppSettings.hapticBookmarks = val
            }

            HStack(spacing: 12) {
                SettingsIconBadge(icon: "globe", color: EaseTokens.coral)
                Text("Meeting Language")
                    .foregroundStyle(EaseTokens.ink)
                Spacer()
                Picker("Meeting Language", selection: $speechLanguage) {
                    ForEach(SpeechLanguageChoice.allCases) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(EaseTokens.inkSecondary)
                .onChange(of: speechLanguage) { _, val in
                    AppSettings.speechLanguage = val
                }
            }

            Toggle(isOn: $speakerLabelling) {
                HStack(spacing: 12) {
                    SettingsIconBadge(icon: "person.wave.2.fill", color: .teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Speaker Labelling")
                            .foregroundStyle(EaseTokens.ink)
                        Text("Best in quiet rooms (Speaker 1..N)")
                            .font(.caption)
                            .foregroundStyle(EaseTokens.inkSecondary)
                    }
                }
            }
            .tint(EaseTokens.green)
            .onChange(of: speakerLabelling) { _, val in
                AppSettings.speakerLabellingEnabled = val
            }

            SettingsToggleRow(
                icon: "lock.fill",
                iconColor: EaseTokens.green,
                title: "Face ID / Passcode Lock",
                isOn: $appLockEnabled
            )
            .onChange(of: appLockEnabled) { _, val in
                AppSettings.appLockEnabled = val
            }

            NavigationLink {
                SharedLinksView(embeddedInStack: true)
            } label: {
                HStack(spacing: 12) {
                    SettingsIconBadge(icon: "link", color: EaseTokens.lilacDeep)
                    Text("Shared Links")
                        .foregroundStyle(EaseTokens.ink)
                }
            }
        }
    }

    private var notificationsSection: some View {
        Section("Notifications & Integrations") {
            SettingsToggleRow(
                icon: "bell.badge.fill",
                iconColor: .red,
                title: "Meeting & Due Reminders",
                isOn: $notificationsEnabled
            )
            .onChange(of: notificationsEnabled) { _, val in
                AppSettings.notificationsEnabled = val
            }

            Button {
                Task {
                    do {
                        try await AsanaTrackerService.shared.connect()
                    } catch {
                        trackerMessage = error.localizedDescription
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    AsanaLogoBadge()
                    Text("Asana")
                        .foregroundStyle(EaseTokens.ink)
                    Spacer()
                    Text(AsanaTrackerService.shared.isConfigured ? "Connect" : "Not configured")
                        .font(.subheadline)
                        .foregroundStyle(EaseTokens.inkSecondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(EaseTokens.inkTertiary)
                }
            }
            .disabled(!AsanaTrackerService.shared.isConfigured)

            Button {
                Task {
                    do {
                        try await JiraTrackerService.shared.connect()
                    } catch {
                        trackerMessage = error.localizedDescription
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    JiraLogoBadge()
                    Text("Jira")
                        .foregroundStyle(EaseTokens.ink)
                    Spacer()
                    Text(JiraTrackerService.shared.isConfigured ? "Connect" : "Not configured")
                        .font(.subheadline)
                        .foregroundStyle(EaseTokens.inkSecondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(EaseTokens.inkTertiary)
                }
            }
            .disabled(!JiraTrackerService.shared.isConfigured)

            if let trackerMessage {
                Text(trackerMessage)
                    .font(.caption)
                    .foregroundStyle(EaseTokens.inkSecondary)
            }
        }
    }

    private var serverSection: some View {
        Section("Server Connection") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SettingsIconBadge(icon: "network", color: .purple)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Backend URL")
                            .foregroundStyle(EaseTokens.ink)
                        if let connectionMessage {
                            Text(connectionMessage)
                                .font(.caption)
                                .foregroundStyle(connectionSuccess ? (geminiConfiguredOnServer == false ? EaseTokens.amber : EaseTokens.green) : EaseTokens.red)
                        }
                    }
                    Spacer()
                    if isTesting { ProgressView() }
                }

                HStack(spacing: 10) {
                    TextField("https://...", text: $serverHost)
                        .font(.footnote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(EaseTokens.surfaceMuted.opacity(0.7))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button("Connect") {
                        EaseHaptics.tap()
                        AppSettings.serverHost = serverHost
                        backend.reloadBaseURL()
                        pingBackend()
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(EaseTokens.coralDeep)
                    .clipShape(Capsule())
                }
            }
            .padding(.vertical, 4)
        }
    }

    #if DEBUG
    private var developerSection: some View {
        Section("Developer & Eval Tools") {
            NavigationLink {
                DebugEvalView()
            } label: {
                HStack(spacing: 12) {
                    SettingsIconBadge(icon: "chart.bar.doc.horizontal", color: .purple)
                    Text("Eval Test Harness")
                        .foregroundStyle(EaseTokens.ink)
                }
            }

            HStack(spacing: 12) {
                SettingsIconBadge(icon: "cpu", color: .blue)
                Text("Engine")
                    .foregroundStyle(EaseTokens.ink)
                Spacer()
                Picker("Engine", selection: $selectedEngine) {
                    ForEach(TranscriptionEngineChoice.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(EaseTokens.inkSecondary)
                .onChange(of: selectedEngine) { _, val in
                    AppSettings.debugTranscriptionEngine = val
                }
            }

            Toggle(isOn: $demoDataEnabled) {
                HStack(spacing: 12) {
                    SettingsIconBadge(icon: "wand.and.stars", color: EaseTokens.amber)
                    Text("Demo Data")
                        .foregroundStyle(EaseTokens.ink)
                }
            }
            .tint(EaseTokens.green)
            .onChange(of: demoDataEnabled) { _, val in
                DebugDemoDataManager.setDemoDataEnabled(val, context: modelContext)
            }
        }
    }
    #endif

    private var appSection: some View {
        Section("App") {
            Button {
                AppSettings.hasCompletedFirstLaunchConsent = false
                showReplayAlert = true
            } label: {
                HStack(spacing: 12) {
                    SettingsIconBadge(icon: "play.circle.fill", color: .orange)
                    Text("Replay App Intro")
                        .foregroundStyle(EaseTokens.ink)
                }
            }

            HStack(spacing: 12) {
                SettingsIconBadge(icon: "info.circle.fill", color: .gray)
                Text("Version")
                    .foregroundStyle(EaseTokens.ink)
                Spacer()
                Text("1.0 (Meetree Pro)")
                    .foregroundStyle(EaseTokens.inkSecondary)
            }
        }
    }

    private var privacyNoticeSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    EaseCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Stored on Your iPhone", systemImage: "iphone")
                                .font(.headline)
                                .foregroundStyle(EaseTokens.ink)
                            Text("Meetings, transcripts, notes, and group memory stay stored locally on your device.")
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                    }

                    EaseCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("AI Processing Transparency", systemImage: "cloud")
                                .font(.headline)
                                .foregroundStyle(EaseTokens.ink)
                            Text("When extracting summaries or transcribing mixed Hinglish audio via Gemini, audio and transcript text are processed in plaintext by Google Gemini (not end-to-end encrypted during Gemini inference) and hard-deleted from the backend as soon as your iPhone syncs.")
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                    }

                    EaseCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Encrypted Share Links", systemImage: "lock.shield")
                                .font(.headline)
                                .foregroundStyle(EaseTokens.ink)
                            Text("Share links are encrypted on-device using AES-GCM; the decryption key stays in the URL #key fragment so the server cannot read shared notes.")
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                    }
                }
                .padding(16)
            }
            .background(EaseTokens.bg)
            .navigationTitle("Data & Privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showPrivacySheet = false }
                }
            }
        }
    }

    private func pingBackend() {
        isTesting = true
        Task {
            let res = await backend.testConnection()
            serverHost = backend.baseURL
            switch res {
            case .success(let health):
                connectionSuccess = true
                geminiConfiguredOnServer = health.gemini_configured
                if health.gemini_configured == false {
                    connectionMessage = "Connected · Add GEMINI_API_KEY in backend/.env"
                } else {
                    connectionMessage = "Connected · Gemini Ready (\(health.model))"
                }
            case .failure(let err):
                connectionSuccess = false
                geminiConfiguredOnServer = nil
                connectionMessage = err.localizedDescription
            }
            isTesting = false
        }
    }
}

private struct SettingsToggleRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                SettingsIconBadge(icon: icon, color: iconColor)
                Text(title)
                    .foregroundStyle(EaseTokens.ink)
            }
        }
        .tint(EaseTokens.green)
    }
}

private struct SettingsIconBadge: View {
    let icon: String
    let color: Color

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

#if DEBUG
#Preview("Settings") {
    NavigationStack {
        SettingsView()
    }
    .modelContainer(EasePreviewData.container)
}
#endif

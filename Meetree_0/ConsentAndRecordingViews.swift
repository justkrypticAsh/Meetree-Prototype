import SwiftData
import SwiftUI

// -------------------------------------------------------------
// First-Launch Consent Wrapper (Presents full Meetree Onboarding)
// -------------------------------------------------------------
struct FirstLaunchConsentView: View {
    var onContinue: () -> Void

    var body: some View {
        OnboardingView(onComplete: onContinue)
    }
}

// -------------------------------------------------------------
// Consent Confirmation Gate ("Before you record" with Mascot)
// -------------------------------------------------------------
struct ConsentGateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rememberForSession = true
    var onConfirmed: (_ rememberForSession: Bool) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                VStack(spacing: 18) {
                    Spacer(minLength: 8)

                    MeetreeMascotView(
                        pose: .mic,
                        size: 136,
                        style: .float,
                        auraColor: EaseTokens.coral
                    )

                    VStack(spacing: 6) {
                        Text("Before you record")
                            .font(.title2.weight(.heavy))
                            .tracking(-0.4)
                            .foregroundStyle(EaseTokens.ink)

                        Text("Ask everyone for permission before you start recording.")
                            .font(.subheadline)
                            .foregroundStyle(EaseTokens.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }

                    Toggle("Remember for this session", isOn: $rememberForSession)
                        .font(.subheadline.weight(.medium))
                        .tint(EaseTokens.coral)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .easeCard(cornerRadius: 16)

                    Spacer(minLength: 8)

                    Button {
                        EaseHaptics.done()
                        AppSettings.sessionConsentRemembered = rememberForSession
                        dismiss()
                        onConfirmed(rememberForSession)
                    } label: {
                        Label("I've told the participants", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(EaseTokens.coralBentoGradient)
                            .clipShape(Capsule())
                            .shadow(color: EaseTokens.coral.opacity(0.24), radius: 10, x: 0, y: 5)
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// -------------------------------------------------------------
// Live Recording Session View (Mascot, Wave-Optics, Timer, Live Activity)
// -------------------------------------------------------------
struct RecordingSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var recorder = AudioRecorderService.shared

    let meeting: Meeting
    var onFinishedProcessingStarted: (Meeting) -> Void

    @State private var showDiscardDialog = false
    @State private var started = false
    @State private var bookmarks: [String] = []

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                VStack(spacing: 0) {
                    HStack {
                        if let groupName = meeting.group?.name {
                            Label(groupName, systemImage: "folder.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(EaseTokens.surfaceMuted)
                                .clipShape(Capsule())
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                    Spacer()

                    MeetreeSpeakingBotView(
                        isPaused: recorder.isPaused,
                        size: 148
                    )
                    .padding(.bottom, 12)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(recorder.isPaused ? EaseTokens.amber : EaseTokens.red)
                            .frame(width: 8, height: 8)
                        Text(recorder.isPaused ? "Paused" : "Recording Live")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(recorder.isPaused ? EaseTokens.amber : EaseTokens.red)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(recorder.isPaused ? EaseTokens.amberSoft : EaseTokens.redSoft)
                    .clipShape(Capsule())
                    .padding(.bottom, 10)

                    Text(meeting.title == "New Meeting" || meeting.title.hasPrefix("Meeting ") ? "Capturing Meeting" : meeting.title)
                        .font(.title2.weight(.heavy))
                        .tracking(-0.5)
                        .foregroundStyle(EaseTokens.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)

                    Text(recorder.formattedDuration)
                        .font(.system(size: 54, weight: .heavy, design: .monospaced))
                        .foregroundStyle(EaseTokens.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .accessibilityLabel("Elapsed recording time \(recorder.formattedDuration)")

                    WaveOpticsWaveformView(isPaused: recorder.isPaused, audioLevels: recorder.audioLevels)
                        .frame(height: 78)
                        .padding(.top, 18)
                        .padding(.bottom, 16)

                    Label("I've told the participants", systemImage: "checkmark.shield.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(EaseTokens.green)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(EaseTokens.greenSoft)
                        .clipShape(Capsule())
                        .padding(.bottom, 12)

                    if let banner = recorder.statusBanner {
                        Text(banner)
                            .font(.footnote)
                            .foregroundStyle(EaseTokens.amber)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    if let err = recorder.errorMessage {
                        Text(err)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(EaseTokens.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    if !bookmarks.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(bookmarks.suffix(2), id: \.self) { mark in
                                Label(mark, systemImage: "bookmark.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(EaseTokens.coralSoft)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.bottom, 10)
                    }

                    Spacer()

                    HStack(spacing: 22) {
                        Button {
                            EaseHaptics.tap()
                            if recorder.isPaused {
                                recorder.resumeRecording()
                            } else {
                                recorder.pauseRecording()
                            }
                        } label: {
                            Image(systemName: recorder.isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(EaseTokens.ink)
                                .frame(width: 62, height: 62)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(recorder.isPaused ? "Resume recording" : "Pause recording")

                        Button {
                            EaseHaptics.medium()
                            let stamp = "Bookmark at \(recorder.formattedDuration)"
                            withAnimation(EaseTokens.springAnimation) {
                                bookmarks.append(stamp)
                            }
                            let existing = meeting.typedNotes.trimmingCharacters(in: .whitespacesAndNewlines)
                            meeting.typedNotes = existing.isEmpty ? "• \(stamp)" : "\(existing)\n• \(stamp)"
                            try? modelContext.save()
                        } label: {
                            Image(systemName: "bookmark.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                                .frame(width: 56, height: 56)
                                .background(EaseTokens.coralSoft)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Bookmark key moment")

                        Button {
                            stopAndSubmit()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 68, height: 68)
                                .background(Color(hex: 0xEF4444))
                                .clipShape(Circle())
                                .shadow(color: Color(hex: 0xEF4444, alpha: 0.28), radius: 14, x: 0, y: 8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Finish and process meeting")
                    }
                    .padding(.bottom, 12)

                    Button("Discard Recording", role: .destructive) {
                        showDiscardDialog = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .padding(.bottom, 20)
                }
                .padding(.horizontal, 18)
            }
            .navigationTitle("Recording")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Discard this recording?", isPresented: $showDiscardDialog, titleVisibility: .visible) {
                Button("Discard Recording", role: .destructive) {
                    let url = recorder.stopRecording()
                    LiveActivityManager.shared.end()
                    if let url { try? FileManager.default.removeItem(at: url) }
                    modelContext.delete(meeting)
                    try? modelContext.save()
                    dismiss()
                }
                Button("Keep Recording", role: .cancel) {}
            }
            .task {
                guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
                guard !started else { return }
                started = true
                let ok = await recorder.startRecording(meetingId: meeting.id)
                if ok {
                    meeting.localAudioFileName = recorder.currentAudioFileName
                    meeting.processingStatus = "recording"
                    try? modelContext.save()
                    LiveActivityManager.shared.start(meetingTitle: meeting.title, groupName: meeting.group?.name)
                }
            }
            .onChange(of: recorder.durationSeconds) { _, secs in
                LiveActivityManager.shared.update(
                    elapsedSeconds: secs,
                    isPaused: recorder.isPaused,
                    groupName: meeting.group?.name
                )
            }
            .onChange(of: recorder.isPaused) { _, paused in
                LiveActivityManager.shared.update(
                    elapsedSeconds: recorder.durationSeconds,
                    isPaused: paused,
                    groupName: meeting.group?.name
                )
            }
        }
    }

    private func stopAndSubmit() {
        EaseHaptics.done()
        let durationMs = recorder.durationSeconds * 1000
        _ = recorder.stopRecording()
        LiveActivityManager.shared.end()
        meeting.durationMs = durationMs
        try? modelContext.save()

        Task {
            await BackgroundJobCoordinator.shared.submitAndTrackMeeting(
                meeting: meeting,
                modelContext: modelContext
            )
        }
        dismiss()
        onFinishedProcessingStarted(meeting)
    }
}

private struct WaveOpticsWaveformView: View {
    let isPaused: Bool
    let audioLevels: [CGFloat]

    private var averageEnergy: CGFloat {
        guard !audioLevels.isEmpty else { return 0.5 }
        let sum = audioLevels.reduce(0, +)
        return max(0.35, min(1.15, (sum / CGFloat(audioLevels.count)) * 1.6))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isPaused)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let midY = size.height / 2
                let amplitudeBase: CGFloat = isPaused ? 2.5 : size.height * 0.34 * averageEnergy

                drawWave(
                    context: context,
                    size: size,
                    midY: midY,
                    phase: t * 3.8,
                    frequency: 2.2,
                    amplitude: amplitudeBase * 0.65,
                    color: EaseTokens.lilacDeep.opacity(isPaused ? 0.25 : 0.45),
                    lineWidth: 2.0
                )

                drawWave(
                    context: context,
                    size: size,
                    midY: midY,
                    phase: -t * 4.6 + 1.1,
                    frequency: 3.1,
                    amplitude: amplitudeBase * 0.85,
                    color: EaseTokens.coral.opacity(isPaused ? 0.35 : 0.85),
                    lineWidth: 2.6
                )

                drawWave(
                    context: context,
                    size: size,
                    midY: midY,
                    phase: t * 5.4 + 2.3,
                    frequency: 1.7,
                    amplitude: amplitudeBase * 0.50,
                    color: EaseTokens.ink.opacity(isPaused ? 0.25 : 0.75),
                    lineWidth: 1.8
                )
            }
        }
    }

    private func drawWave(
        context: GraphicsContext,
        size: CGSize,
        midY: CGFloat,
        phase: Double,
        frequency: Double,
        amplitude: CGFloat,
        color: Color,
        lineWidth: CGFloat
    ) {
        var path = Path()
        let step: CGFloat = 2
        var x: CGFloat = 0
        while x <= size.width {
            let norm = Double(x / size.width)
            let envelope = sin(norm * .pi)
            let angle = norm * .pi * 2 * frequency + phase
            let y = midY + CGFloat(sin(angle) * envelope) * amplitude
            if x == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
            x += step
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
    }
}

// -------------------------------------------------------------
// Processing Status View (Meetree Analyzing Mascot + Honest Polling)
// -------------------------------------------------------------
struct ProcessingStatusView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var meeting: Meeting
    var onCompleted: ((Meeting) -> Void)? = nil

    @State private var didNotifyCompletion = false

    private let stages = [
        "Uploading audio…",
        "Transcribing meeting…",
        "Generating Minutes of Meeting…"
    ]

    private var stageIndex: Int {
        switch meeting.processingStatus {
        case "queued": return 0
        case "transcribing": return 1
        case "extracting": return 2
        case "completed": return 3
        default: return 1
        }
    }

    private var progressValue: Double {
        switch meeting.processingStatus {
        case "queued": return 0.22
        case "transcribing": return 0.52
        case "extracting": return 0.82
        case "completed": return 1.0
        default: return 0.35
        }
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            VStack(spacing: 24) {
                Spacer()

                if meeting.processingStatus == "failed" {
                    MeetreeMascotView(
                        pose: .thinking,
                        size: 132,
                        style: .float,
                        auraColor: EaseTokens.amber
                    )

                    VStack(spacing: 8) {
                        Text("Processing Failed")
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(EaseTokens.ink)

                        Text(meeting.processingError ?? "Unable to reach the server.")
                            .font(.subheadline)
                            .foregroundStyle(EaseTokens.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    Button {
                        EaseHaptics.tap()
                        Task {
                            await BackgroundJobCoordinator.shared.submitAndTrackMeeting(
                                meeting: meeting,
                                modelContext: modelContext
                            )
                        }
                    } label: {
                        Label("Retry Processing", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 26)
                            .frame(height: 48)
                            .background(EaseTokens.coralBentoGradient)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    ZStack {
                        Circle()
                            .stroke(EaseTokens.surfaceMuted, lineWidth: 8)
                            .frame(width: 156, height: 156)

                        Circle()
                            .trim(from: 0, to: progressValue)
                            .stroke(
                                EaseTokens.coralBentoGradient,
                                style: StrokeStyle(lineWidth: 8, lineCap: .round)
                            )
                            .frame(width: 156, height: 156)
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.55), value: progressValue)

                        MeetreeAnalyzingBotView(progress: progressValue, size: 124)
                    }

                    VStack(spacing: 6) {
                        Text(meeting.processingStatus == "completed" ? "Minutes Ready" : "Analyzing Recording")
                            .font(.title2.weight(.heavy))
                            .tracking(-0.4)
                            .foregroundStyle(EaseTokens.ink)

                        Text(statusHeadline)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(EaseTokens.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(stages.enumerated()), id: \.offset) { idx, label in
                            HStack(spacing: 10) {
                                Image(systemName: idx < stageIndex ? "checkmark.circle.fill" : (idx == stageIndex ? "circle.dotted" : "circle"))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(idx < stageIndex ? EaseTokens.green : (idx == stageIndex ? EaseTokens.coralDeep : EaseTokens.inkTertiary))

                                Text(label.replacingOccurrences(of: "…", with: ""))
                                    .font(.subheadline.weight(idx <= stageIndex ? .semibold : .regular))
                                    .foregroundStyle(idx <= stageIndex ? EaseTokens.ink : EaseTokens.inkTertiary)

                                Spacer()
                            }
                        }
                    }
                    .padding(16)
                    .easeCard()
                    .padding(.horizontal, 24)

                    Text("You can leave this screen—your notes will update automatically when ready.")
                        .font(.caption)
                        .foregroundStyle(EaseTokens.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                Spacer()
            }
        }
        .onAppear {
            checkCompletionOrStartPolling()
        }
        .onChange(of: meeting.jobId) { _, _ in
            checkCompletionOrStartPolling()
        }
        .onChange(of: meeting.processingStatus) { _, status in
            if status == "completed" {
                triggerAutoComplete()
            }
        }
    }

    private func checkCompletionOrStartPolling() {
        if meeting.processingStatus == "completed" {
            triggerAutoComplete()
        } else if let _ = meeting.jobId,
                  meeting.processingStatus != "failed",
                  !BackgroundJobCoordinator.shared.activePollingMeetingIds.contains(meeting.id) {
            BackgroundJobCoordinator.shared.startPolling(meeting: meeting, modelContext: modelContext)
        }
    }

    private func triggerAutoComplete() {
        guard !didNotifyCompletion else { return }
        didNotifyCompletion = true
        EaseHaptics.done()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            if let onCompleted {
                onCompleted(meeting)
            } else {
                dismiss()
            }
        }
    }

    private var statusHeadline: String {
        switch meeting.processingStatus {
        case "queued": return "Uploading audio…"
        case "transcribing": return "Transcribing meeting…"
        case "extracting": return "Creating minutes…"
        case "completed": return "Everything is ready!"
        default: return "Analyzing meeting…"
        }
    }
}

#if DEBUG
#Preview("Onboarding") {
    FirstLaunchConsentView {}
}

#Preview("Consent Gate") {
    ConsentGateSheet { _ in }
}

#Preview("Recording Session") {
    RecordingSessionView(meeting: EasePreviewData.sampleMeeting) { _ in }
        .modelContainer(EasePreviewData.container)
}

#Preview("Processing Status") {
    NavigationStack {
        ProcessingStatusView(meeting: EasePreviewData.processingMeeting)
    }
    .modelContainer(EasePreviewData.container)
}
#endif

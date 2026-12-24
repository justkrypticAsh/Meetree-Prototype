import AVFoundation
import SwiftUI

struct SpeechBriefPlayerView: View {
    let script: String
    let title: String

    @StateObject private var speech = SpeechBriefService()
    @State private var showText = true

    var body: some View {
        EaseCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("60–90s Brief", systemImage: "waveform.and.mic")
                        .font(.headline)
                        .foregroundStyle(EaseColors.accent)

                    Spacer()

                    Button(showText ? "Hide Text" : "Read") {
                        EaseHaptics.tap()
                        showText.toggle()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EaseColors.accent)
                }

                if showText {
                    Text(script.isEmpty ? "No brief generated for this meeting." : script)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineSpacing(4)
                }

                if !script.isEmpty {
                    ProgressView(value: speech.progressFraction)
                        .tint(EaseColors.accent)
                        .accessibilityLabel("Brief playback progress")

                    HStack(spacing: 12) {
                        Button {
                            EaseHaptics.tap()
                            if speech.isSpeaking {
                                speech.pause()
                            } else if speech.isPaused {
                                speech.resume()
                            } else {
                                speech.speakBrief(script: script)
                            }
                        } label: {
                            Label(
                                speech.isSpeaking ? "Pause" : (speech.isPaused ? "Resume" : "Listen"),
                                systemImage: speech.isSpeaking ? "pause.fill" : "play.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(EaseColors.accent)
                        .accessibilityLabel(speech.isSpeaking ? "Pause brief playback" : "Listen to 60 to 90 second brief")

                        if speech.isSpeaking || speech.isPaused {
                            Button {
                                EaseHaptics.tap()
                                speech.stop()
                            } label: {
                                Label("Stop", systemImage: "stop.fill")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }

                        Spacer()

                        Menu {
                            Button("Normal (1.0x)") { speech.speechRate = AVSpeechUtteranceDefaultSpeechRate }
                            Button("Faster (1.2x)") { speech.speechRate = min(0.65, AVSpeechUtteranceDefaultSpeechRate * 1.15) }
                            Button("Slower (0.85x)") { speech.speechRate = max(0.35, AVSpeechUtteranceDefaultSpeechRate * 0.85) }
                        } label: {
                            Image(systemName: "gauge.with.dots.needle.33percent")
                                .font(.body)
                        }
                        .accessibilityLabel("Brief playback speed")
                    }
                }
            }
        }
        .onDisappear {
            speech.stop()
        }
    }
}

#if DEBUG
#Preview("Speech Brief Player") {
    SpeechBriefPlayerView(
        script: EasePreviewData.sampleMeeting.brief60_90s,
        title: EasePreviewData.sampleMeeting.title
    )
    .padding()
    .background(EaseAmbientBackground())
}
#endif

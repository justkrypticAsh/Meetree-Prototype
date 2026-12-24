import SwiftUI

struct AudioSnippetItem: Identifiable, Hashable {
    let id: String
    let title: String
    let quoteText: String
    let speaker: String
    let startMs: Int
    let endMs: Int
    let audioURL: URL?

    init(
        id: String = UUID().uuidString,
        title: String,
        quoteText: String,
        speaker: String,
        startMs: Int,
        endMs: Int,
        audioURL: URL?
    ) {
        self.id = id
        self.title = title
        self.quoteText = quoteText
        self.speaker = speaker
        self.startMs = startMs
        self.endMs = endMs
        self.audioURL = audioURL
    }
}

struct AudioSnippetSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let snippet: AudioSnippetItem
    @StateObject private var audioPlayer = AudioPlayerService()

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                EaseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(snippet.speaker, systemImage: "person.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EaseColors.accent)

                            Spacer()

                            Text("\(snippet.startMs / 1000)s – \(snippet.endMs / 1000)s")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }

                        // Accessible caption / quote display
                        VStack(alignment: .leading, spacing: 4) {
                            Text("CAPTION")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Text("\"\(snippet.quoteText)\"")
                                .font(.body)
                                .italic()
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Caption from \(snippet.speaker): \(snippet.quoteText)")

                if let url = snippet.audioURL, FileManager.default.fileExists(atPath: url.path) {
                    ProgressView(
                        value: min(1.0, max(0.0, (audioPlayer.currentPositionSeconds - Double(snippet.startMs) / 1000.0) / max(1.0, Double(snippet.endMs - snippet.startMs) / 1000.0)))
                    )
                    .tint(EaseColors.accent)
                    .accessibilityLabel("Audio snippet playback progress")

                    Button {
                        togglePlayback(url: url)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                            Text(audioPlayer.isPlaying ? "Pause Snippet" : "Play Source Snippet")
                        }
                    }
                    .buttonStyle(EasePrimaryButtonStyle())
                    .accessibilityLabel(audioPlayer.isPlaying ? "Pause audio snippet" : "Play source audio snippet")
                } else {
                    Text("Local audio recording is not on this device.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let err = audioPlayer.playbackError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Spacer()
            }
            .padding(16)
            .background(EaseTokens.bg)
            .navigationTitle("Source Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        audioPlayer.stop()
                        dismiss()
                    }
                    .font(.headline)
                    .foregroundStyle(EaseColors.accent)
                }
            }
            .onDisappear {
                audioPlayer.stop()
            }
        }
        .presentationDetents([.fraction(0.42), .medium])
    }

    private func togglePlayback(url: URL) {
        EaseHaptics.tap()
        if audioPlayer.isPlaying {
            audioPlayer.stop()
        } else {
            audioPlayer.playSnippet(
                from: url,
                startMs: snippet.startMs,
                endMs: snippet.endMs > snippet.startMs ? snippet.endMs : (snippet.startMs + 6000),
                title: snippet.title
            )
        }
    }
}

#if DEBUG
#Preview("Audio Snippet Sheet") {
    AudioSnippetSheetView(
        snippet: AudioSnippetItem(
            title: "Decision Quote",
            quoteText: "Gemini pe Hinglish aur speed dono best aa rahi hai, wahi default rakhte hain.",
            speaker: "Speaker 2 (Sahil)",
            startMs: 30_000,
            endMs: 52_000,
            audioURL: nil
        )
    )
}
#endif

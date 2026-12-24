import SwiftData
import SwiftUI

struct SpeakerLabellingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var player = AudioPlayerService()

    @Bindable var meeting: Meeting
    @State private var mappings: [String: String] = [:]

    private var speakerLabels: [String] {
        let labels = Array(Set(meeting.segments.map(\.speaker_label).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })).sorted()
        if !labels.isEmpty { return labels }
        return meeting.segments.isEmpty ? [] : ["Speaker 1"]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Assign participant names to voices before sharing.", systemImage: "person.wave.2.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(EaseTokens.lilacDeep)
                }

                if speakerLabels.isEmpty {
                    ContentUnavailableView(
                        "No Transcript Segments Yet",
                        systemImage: "person.wave.2",
                        description: Text("Participants are saved on this meeting. Transcript speaker clips will appear once audio segments are extracted.")
                    )
                } else {
                    Section("Speakers (\(speakerLabels.count))") {
                        ForEach(speakerLabels, id: \.self) { rawLabel in
                            let firstSegment = meeting.segments.first(where: { $0.speaker_label == rawLabel })
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(rawLabel)
                                        .font(.headline)
                                    Spacer()
                                    if let seg = firstSegment, let audioURL = meeting.audioURL {
                                        Button {
                                            EaseHaptics.tap()
                                            if player.isPlaying {
                                                player.stop()
                                            } else {
                                                player.playSnippet(
                                                    from: audioURL,
                                                    startMs: seg.start_ms,
                                                    endMs: max(seg.start_ms + 5000, seg.end_ms),
                                                    title: rawLabel
                                                )
                                            }
                                        } label: {
                                            Label(player.isPlaying ? "Stop Clip" : "Play Clip", systemImage: player.isPlaying ? "stop.fill" : "play.fill")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(EaseColors.accent)
                                    }
                                }

                                if let seg = firstSegment {
                                    Text("\"\(seg.text)\"")
                                        .font(.caption)
                                        .italic()
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                TextField("Assign name (e.g. \(meeting.participants.first?.name ?? "Speaker"))", text: Binding(
                                    get: { mappings[rawLabel] ?? "" },
                                    set: { mappings[rawLabel] = $0 }
                                ))

                                if !meeting.participants.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(meeting.participants) { p in
                                                Button(p.name) {
                                                    mappings[rawLabel] = p.name
                                                    EaseHaptics.selection()
                                                }
                                                .font(.caption.weight(.medium))
                                                .buttonStyle(.bordered)
                                                .controlSize(.mini)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Name Speakers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        player.stop()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        player.stop()
                        meeting.speakerMappings = mappings.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
                        try? modelContext.save()
                        EaseHaptics.done()
                        dismiss()
                    }
                }
            }
            .onAppear {
                mappings = meeting.speakerMappings
            }
            .onDisappear {
                player.stop()
            }
        }
    }
}

#if DEBUG
#Preview("Speaker Labelling") {
    SpeakerLabellingSheet(meeting: EasePreviewData.sampleMeeting)
        .modelContainer(EasePreviewData.container)
}
#endif

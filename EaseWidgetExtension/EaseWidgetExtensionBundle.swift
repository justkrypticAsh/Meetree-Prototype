import ActivityKit
import SwiftUI
import WidgetKit

@main
struct EaseWidgetExtensionBundle: WidgetBundle {
    var body: some Widget {
        EaseRecordingLiveActivity()
    }
}

struct EaseRecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: EaseRecordingAttributes.self) { context in
            // Lock Screen / Banner Live Activity
            HStack(spacing: 12) {
                Image(systemName: context.state.isPaused ? "pause.circle.fill" : "record.circle.fill")
                    .font(.title2)
                    .foregroundStyle(context.state.isPaused ? Color.orange : Color(red: 0.941, green: 0.392, blue: 0.353))

                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.meetingTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text(context.state.isPaused ? "Paused" : (context.state.groupName ?? "Recording in-person"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(formatDuration(context.state.elapsedSeconds))
                    .font(.title3.monospacedDigit().bold())

                Link(destination: URL(string: "meetree://recording/toggle-pause")!) {
                    Image(systemName: context.state.isPaused ? "play.fill" : "pause.fill")
                        .padding(8)
                        .background(.quaternary)
                        .clipShape(Circle())
                }
                .accessibilityLabel(context.state.isPaused ? "Resume recording" : "Pause recording")

                Link(destination: URL(string: "meetree://recording/stop")!) {
                    Image(systemName: "stop.fill")
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Color(red: 0.941, green: 0.392, blue: 0.353))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Stop recording")
            }
            .padding(14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(
                        context.state.isPaused ? "Paused" : "Live",
                        systemImage: context.state.isPaused ? "pause.circle.fill" : "record.circle.fill"
                    )
                    .font(.caption.bold())
                    .foregroundStyle(context.state.isPaused ? .orange : Color(red: 0.941, green: 0.392, blue: 0.353))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(formatDuration(context.state.elapsedSeconds))
                        .font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.meetingTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 16) {
                        Link(destination: URL(string: "meetree://recording/toggle-pause")!) {
                            Label(context.state.isPaused ? "Resume" : "Pause", systemImage: context.state.isPaused ? "play.fill" : "pause.fill")
                                .font(.caption.bold())
                        }
                        Link(destination: URL(string: "meetree://recording/stop")!) {
                            Label("Stop", systemImage: "stop.fill")
                                .font(.caption.bold())
                                .foregroundStyle(Color(red: 0.941, green: 0.392, blue: 0.353))
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "record.circle.fill")
                    .foregroundStyle(context.state.isPaused ? .orange : Color(red: 0.941, green: 0.392, blue: 0.353))
            } compactTrailing: {
                Text(formatDuration(context.state.elapsedSeconds))
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "waveform")
                    .foregroundStyle(Color(red: 0.941, green: 0.392, blue: 0.353))
            }
        }
    }

    private func formatDuration(_ secs: Int) -> String {
        String(format: "%02d:%02d", secs / 60, secs % 60)
    }
}

import SwiftUI

enum MeetingCardDisplayMode {
    case standard
    case taskContext
}

struct ThreadDeckCardView: View {
    let group: MeetingGroup
    var index: Int = 0
    var expansionProgress: CGFloat = 0
    let onTap: () -> Void

    private var meetingCount: Int {
        group.meetings.count
    }

    private var totalTaskCount: Int {
        group.meetings.flatMap(\.actionItems).filter { $0.status != "not_relevant" }.count
    }

    private var openTaskCount: Int {
        group.meetings.flatMap(\.actionItems).filter(\.isOpen).count
    }

    private var latestMeetingTitle: String? {
        group.meetings.sorted { $0.createdAt > $1.createdAt }.first?.title
    }

    private var tasksLabel: String {
        if totalTaskCount == 0 {
            return "0 tasks"
        }
        if openTaskCount == 0 {
            return "\(totalTaskCount) done"
        }
        return "\(openTaskCount) open"
    }

    private var tasksIconName: String {
        if totalTaskCount == 0 { return "checklist" }
        return openTaskCount == 0 ? "checkmark.circle.fill" : "checklist"
    }

    private var isCoralCard: Bool {
        index.isMultiple(of: 2)
    }

    private var backgroundGradient: LinearGradient {
        if isCoralCard {
            return LinearGradient(
                colors: [Color(hex: 0xCE4E24), Color(hex: 0xDD6237), Color(hex: 0xEA7B52)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [Color(hex: 0xF3E2FF), Color(hex: 0xE6C6FA)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var primaryTextColor: Color {
        isCoralCard ? .white : EaseTokens.ink
    }

    private var secondaryTextColor: Color {
        isCoralCard ? Color.white.opacity(0.95) : EaseTokens.ink.opacity(0.74)
    }

    private var pillBackground: Color {
        isCoralCard ? Color.white.opacity(0.24) : Color.white.opacity(0.68)
    }

    private var pillTextColor: Color {
        isCoralCard ? .white : Color(hex: 0x522882)
    }

    private var clampedProgress: CGFloat {
        min(1, max(0, expansionProgress))
    }

    private var detailOpacity: Double {
        Double(min(1, max(0, (clampedProgress - 0.22) / 0.78)))
    }

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                Circle()
                    .stroke(
                        isCoralCard ? Color.white.opacity(0.14) : Color(hex: 0x7A3EB8, alpha: 0.10),
                        lineWidth: 16
                    )
                    .frame(width: 108, height: 108)
                    .offset(x: 34, y: -34)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(isCoralCard ? 0.14 : 0.42), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 56
                        )
                    )
                    .frame(width: 112, height: 112)
                    .offset(x: 24, y: -24)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform")
                                .font(.caption2.weight(.bold))
                            Text(group.updatedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(secondaryTextColor)

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            Label(tasksLabel, systemImage: tasksIconName)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(isCoralCard ? .white : Color(hex: 0x522882))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(isCoralCard ? Color.black.opacity(0.20) : Color(hex: 0x7A3EB8, alpha: 0.14))
                                .clipShape(Capsule())

                            Text("\(meetingCount) \(meetingCount == 1 ? "Meeting" : "Meetings")")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(pillTextColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(pillBackground)
                                .clipShape(Capsule())
                        }
                    }

                    Text(group.name)
                        .font(.title3.weight(.bold))
                        .tracking(-0.35)
                        .foregroundStyle(primaryTextColor)
                        .lineLimit(1)
                        .scaleEffect(1.0 + (0.12 * (1.0 - clampedProgress)), anchor: .leading)
                        .padding(.top, 16 - (6 * clampedProgress))

                    VStack(alignment: .leading, spacing: 0) {
                        Text(group.summary.isEmpty ? "Continuous memory across linked meetings." : group.summary)
                            .font(.subheadline)
                            .lineSpacing(3)
                            .foregroundStyle(secondaryTextColor)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 6)

                        if let latestMeetingTitle, !latestMeetingTitle.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "text.bubble.fill")
                                    .font(.caption2.weight(.semibold))
                                Text("Latest: \(latestMeetingTitle)")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(primaryTextColor.opacity(0.92))
                            .padding(.top, 10)
                        }

                        if totalTaskCount > 0 {
                            let doneCount = totalTaskCount - openTaskCount
                            HStack(spacing: 6) {
                                Image(systemName: "checklist")
                                    .font(.caption2.weight(.semibold))
                                Text("Action items: \(doneCount) done · \(openTaskCount) open")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(primaryTextColor.opacity(0.88))
                            .padding(.top, 5)
                        }
                    }
                    .opacity(detailOpacity)
                    .frame(maxHeight: clampedProgress > 0.02 ? nil : 0, alignment: .top)
                    .clipped()
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 12 + (4 * clampedProgress))
            }
            .frame(maxWidth: .infinity, minHeight: 84 + (76 * clampedProgress), alignment: .topLeading)
            .background(backgroundGradient)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isCoralCard ? 0.34 : 0.72),
                                Color.white.opacity(isCoralCard ? 0.08 : 0.25)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
            )
            .shadow(
                color: Color(hex: isCoralCard ? 0x9E2F0E : 0x7A3EB8, alpha: 0.14 + (0.04 * clampedProgress)),
                radius: 8 + (4 * clampedProgress),
                x: 0,
                y: 4 + (2 * clampedProgress)
            )
        }
        .buttonStyle(.plain)
    }
}

struct MeetingCardView: View {
    let meeting: Meeting
    var cardOpacity: Double = 1.0
    var showAgendaChevron: Bool = true
    var displayMode: MeetingCardDisplayMode = .standard
    let onTap: () -> Void

    @State private var isExpanded = false

    private var relevantTasks: [ActionItemRecord] {
        meeting.actionItems.filter { $0.status != "not_relevant" }
    }

    private var totalTasks: Int {
        relevantTasks.count
    }

    private var doneTasks: Int {
        relevantTasks.filter { $0.status == "done" }.count
    }

    private var openTasks: Int {
        relevantTasks.filter(\.isOpen).count
    }

    private var taskProgress: Double {
        guard totalTasks > 0 else { return 0 }
        return Double(doneTasks) / Double(totalTasks)
    }

    private var taskSummaryText: String {
        if totalTasks == 0 {
            return "No tasks"
        }
        if openTasks == 0 {
            return "\(totalTasks)/\(totalTasks) done"
        }
        return "\(openTasks) open · \(totalTasks) tasks"
    }

    private var agendaPoints: [String] {
        if !meeting.agendaPoints.isEmpty {
            return meeting.agendaPoints
        }
        return meeting.keyPoints
    }

    private var displayTitle: String {
        if meeting.title == "New Meeting" || meeting.title.hasPrefix("Meeting ") {
            return meeting.processingStatus == "completed" ? "In-Person Discussion" : "Naming from discussion…"
        }
        return meeting.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text(meeting.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                            )

                        Spacer(minLength: 6)

                        if displayMode == .taskContext {
                            HStack(spacing: 5) {
                                Image(systemName: "person.2.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.white.opacity(0.84))
                                Text("\(meeting.participants.count) \(meeting.participants.count == 1 ? "Member" : "Members")")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Color.white.opacity(0.92))
                            }
                        } else {
                            HStack(spacing: 5) {
                                ZStack {
                                    Circle()
                                        .stroke(Color.white.opacity(0.22), lineWidth: 2)
                                    if totalTasks > 0 {
                                        Circle()
                                            .trim(from: 0, to: max(0.12, taskProgress))
                                            .stroke(
                                                openTasks == 0 ? Color(hex: 0x4ADE80) : EaseTokens.coral,
                                                style: StrokeStyle(lineWidth: 2, lineCap: .round)
                                            )
                                            .rotationEffect(.degrees(-90))
                                    }
                                }
                                .frame(width: 13, height: 13)

                                Text(taskSummaryText)
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(openTasks > 0 ? Color.white.opacity(0.94) : Color.white.opacity(0.76))
                            }
                        }
                    }
                    .padding(.bottom, 8)

                    Text(displayTitle)
                        .font(.headline.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .lineLimit(displayMode == .taskContext ? 2 : 1)

                    HStack(spacing: 8) {
                        if displayMode == .taskContext {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(EaseTokens.coral)

                            Text(agendaPoints.isEmpty ? "No agenda points" : "\(agendaPoints.count) \(agendaPoints.count == 1 ? "Agenda point" : "Agenda points")")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.88))
                        } else if meeting.participants.isEmpty {
                            Text(meeting.processingStatus == "completed" ? "Add participants" : "Processing…")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.86))
                        } else {
                            AvatarStack(
                                participants: meeting.participants.map(\.name),
                                borderColor: Color(hex: 0x3D1528)
                            )
                            Text("\(meeting.participants.count) \(meeting.participants.count == 1 ? "Member" : "Members")")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.86))
                        }
                    }
                    .padding(.top, 10)
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white.opacity(0.78))
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            if showAgendaChevron && isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 0.75)
                        .padding(.top, 12)

                    Text("Agenda")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.white.opacity(0.58))
                        .padding(.top, 2)

                    if agendaPoints.isEmpty {
                        Text("No agenda points added yet.")
                            .font(.footnote)
                            .foregroundStyle(Color.white.opacity(0.66))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(agendaPoints.enumerated()), id: \.offset) { _, point in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(EaseTokens.coral)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 6)

                                    Text(point)
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(Color.white.opacity(0.90))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if showAgendaChevron {
                Button {
                    withAnimation(EaseTokens.springAnimation) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .padding(.top, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Hide agenda" : "Show agenda")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, showAgendaChevron ? 8 : 14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(alignment: .topTrailing) {
            ZStack(alignment: .topTrailing) {
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x450C26, alpha: 0.96 * cardOpacity), location: 0.0),
                        .init(color: Color(hex: 0x52122F, alpha: 0.88 * cardOpacity), location: 0.50),
                        .init(color: Color(hex: 0x5E1738, alpha: 0.80 * cardOpacity), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 18)
                    .frame(width: 112, height: 112)
                    .offset(x: 34, y: -34)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
        .shadow(color: Color(hex: 0x2B0C1B, alpha: 0.12), radius: 10, x: 0, y: 5)
    }
}

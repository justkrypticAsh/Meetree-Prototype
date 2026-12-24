import SwiftData
import SwiftUI

struct GroupOverviewView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var group: MeetingGroup

    @State private var isManagingMeetings = false
    @State private var pendingDeleteMeeting: Meeting?
    @State private var showDeleteGroupConfirm = false

    private var sortedMeetings: [Meeting] {
        group.meetings.sorted { $0.createdAt > $1.createdAt }
    }

    private var latestConnections: [(meeting: Meeting, connection: ConnectionDTO)] {
        sortedMeetings.flatMap { m in
            m.connections.map { (m, $0) }
        }
    }

    private var allRelevantTasks: [ActionItemRecord] {
        group.meetings.flatMap(\.actionItems).filter { $0.status != "not_relevant" }
    }

    private var openActionCount: Int {
        allRelevantTasks.filter(\.isOpen).count
    }

    private var doneActionCount: Int {
        allRelevantTasks.filter { $0.status == "done" }.count
    }

    private var uniqueParticipants: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for m in sortedMeetings {
            for p in m.participants.map(\.name) where !seen.contains(p) {
                seen.insert(p)
                result.append(p)
            }
        }
        for n in group.keyNames where !seen.contains(n) {
            seen.insert(n)
            result.append(n)
        }
        return result
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Airy Editorial Header (matches ThreadDetailScreen)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.name)
                            .font(.largeTitle.weight(.bold))
                            .tracking(-0.8)
                            .foregroundStyle(EaseTokens.ink)

                        HStack(spacing: 8) {
                            Text("Linked Meeting")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EaseTokens.coralDeep)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(EaseTokens.coralSoft)
                                .clipShape(Capsule())

                            Text("·")
                                .foregroundStyle(EaseTokens.inkSecondary)

                            Text("Updated \(group.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }

                        Text(group.summary.isEmpty ? "No running brief yet. Record or link meetings to build group memory." : group.summary)
                            .font(.subheadline)
                            .lineSpacing(3.5)
                            .foregroundStyle(EaseTokens.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                    .padding(.bottom, 20)

                    // Hero "What changed" Bento Card (matches ThreadChangeBentoCard)
                    let latestChange = latestConnections.first
                    let heroText = latestChange?.connection.note
                        ?? (group.summary.isEmpty ? "All linked meetings synced" : group.summary)
                    let heroTime = latestChange?.meeting.createdAt.formatted(date: .abbreviated, time: .omitted)
                        ?? group.updatedAt.formatted(date: .abbreviated, time: .omitted)

                    NavigationLink(
                        value: latestChange.map { EaseRoute.meetingMoM($0.meeting) }
                            ?? (sortedMeetings.first.map { EaseRoute.meetingMoM($0) } ?? EaseRoute.groupOverview(group))
                    ) {
                        ZStack(alignment: .topTrailing) {
                            Circle()
                                .stroke(Color.white.opacity(0.15), lineWidth: 18)
                                .frame(width: 120, height: 120)
                                .offset(x: 34, y: -34)

                            VStack(alignment: .leading, spacing: 12) {
                                Label("What changed", systemImage: "sparkles")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.18))
                                    .clipShape(Capsule())

                                Text(heroText)
                                    .font(.title3.weight(.bold))
                                    .lineSpacing(3)
                                    .foregroundStyle(.white)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                HStack {
                                    Text("\(sortedMeetings.count) meetings · \(openActionCount) open · \(heroTime)")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.86))
                                    Spacer()
                                    if !uniqueParticipants.isEmpty {
                                        AvatarStack(names: uniqueParticipants, maxVisible: 3, size: 22)
                                    }
                                }
                            }
                            .padding(20)
                        }
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(hex: 0xDF5C32),
                                    Color(hex: 0xBD5388),
                                    Color(hex: 0x8F4BE8)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: EaseTokens.coral.opacity(0.18), radius: 14, x: 0, y: 8)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 22)

                    if !group.summary.isEmpty {
                        SpeechBriefPlayerView(script: group.summary, title: group.name)
                            .padding(.bottom, 20)
                    }

                    // Earlier Updates
                    if latestConnections.count > 1 {
                        SectionHeaderRow(title: "Earlier updates")

                        VStack(spacing: 0) {
                            ForEach(Array(latestConnections.dropFirst().prefix(4).enumerated()), id: \.element.connection.id) { idx, pair in
                                NavigationLink(value: EaseRoute.meetingMoM(pair.meeting)) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "sparkle")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(EaseTokens.lilacDeep)
                                            .frame(width: 28, height: 28)
                                            .background(EaseTokens.lilacSoft)
                                            .clipShape(Circle())

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(pair.connection.note)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(EaseTokens.ink)
                                                .multilineTextAlignment(.leading)
                                            Text(pair.meeting.title)
                                                .font(.caption2)
                                                .foregroundStyle(EaseTokens.inkSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(EaseTokens.inkSecondary.opacity(0.5))
                                    }
                                    .padding(14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if idx < min(latestConnections.count - 1, 4) - 1 {
                                    Divider().padding(.leading, 54)
                                }
                            }
                        }
                        .easeCard(cornerRadius: 20)
                        .padding(.bottom, 22)
                    }

                    // Decisions & Open Questions
                    if !group.decisions.isEmpty || !group.openQuestions.isEmpty {
                        SectionHeaderRow(title: "Current State")

                        VStack(spacing: 10) {
                            if !group.decisions.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label("Decisions", systemImage: "checkmark.seal.fill")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(EaseTokens.green)
                                    ForEach(group.decisions, id: \.self) { dec in
                                        Text("• \(dec)")
                                            .font(.subheadline)
                                            .foregroundStyle(EaseTokens.ink)
                                    }
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .easeCard()
                            }

                            if !group.openQuestions.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label("Open Questions", systemImage: "questionmark.circle.fill")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(EaseTokens.amber)
                                    ForEach(group.openQuestions, id: \.self) { q in
                                        Text("• \(q)")
                                            .font(.subheadline)
                                            .foregroundStyle(EaseTokens.ink)
                                    }
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .easeCard()
                            }
                        }
                        .padding(.bottom, 22)
                    }

                    // Chronological Timeline (matches ThreadDetailScreen)
                    SectionHeaderRow(
                        title: "Timeline",
                        trailingText: isManagingMeetings ? nil : "\(sortedMeetings.count)",
                        trailingColor: EaseTokens.inkSecondary,
                        actionTitle: isManagingMeetings ? "Done" : nil,
                        action: isManagingMeetings ? {
                            withAnimation(EaseTokens.springAnimation) {
                                isManagingMeetings = false
                            }
                        } : nil
                    )

                    if sortedMeetings.isEmpty {
                        VStack(spacing: 10) {
                            MeetreeMascotView(pose: .happy, size: 96, style: .float)
                            Text("No Meetings Linked")
                                .font(.headline)
                                .foregroundStyle(EaseTokens.ink)
                            Text("Link a meeting to this group to build continuous context.")
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .easeCard()
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(sortedMeetings.enumerated()), id: \.element.id) { idx, meeting in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(spacing: 0) {
                                        Circle()
                                            .fill(idx == 0 ? EaseTokens.coral : EaseTokens.lilacDeep)
                                            .frame(width: 10, height: 10)
                                            .overlay(Circle().stroke(.white, lineWidth: 2))
                                            .padding(.top, 18)

                                        if idx < sortedMeetings.count - 1 {
                                            Rectangle()
                                                .fill(EaseTokens.border)
                                                .frame(width: 2)
                                                .frame(maxHeight: .infinity)
                                                .padding(.top, 4)
                                        }
                                    }
                                    .frame(width: 12)

                                    HStack(alignment: .center, spacing: 10) {
                                        NavigationLink(value: EaseRoute.meetingMoM(meeting)) {
                                            VStack(alignment: .leading, spacing: 6) {
                                                HStack {
                                                    Text(meeting.title)
                                                        .font(.subheadline.weight(.bold))
                                                        .foregroundStyle(EaseTokens.ink)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                    Spacer()
                                                    Image(systemName: "chevron.right")
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(EaseTokens.inkTertiary)
                                                }
                                                Text(meeting.createdAt.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.caption)
                                                    .foregroundStyle(EaseTokens.inkSecondary)
                                                if !meeting.summary.isEmpty {
                                                    Text(meeting.summary)
                                                        .font(.footnote)
                                                        .foregroundStyle(EaseTokens.inkSecondary)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                }
                                            }
                                            .padding(14)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .easeCard()
                                        }
                                        .buttonStyle(.plain)

                                        if isManagingMeetings {
                                            Button {
                                                pendingDeleteMeeting = meeting
                                            } label: {
                                                Image(systemName: "minus.circle.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(EaseTokens.red)
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel("Delete \(meeting.title)")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        withAnimation(EaseTokens.springAnimation) {
                            isManagingMeetings.toggle()
                        }
                    } label: {
                        Label(
                            isManagingMeetings ? "Done Managing" : "Delete a Meeting",
                            systemImage: isManagingMeetings ? "checkmark" : "minus.circle"
                        )
                    }

                    Divider()

                    Button(role: .destructive) {
                        showDeleteGroupConfirm = true
                    } label: {
                        Label("Delete Group", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                }
                .tint(EaseTokens.ink)
                .accessibilityLabel("Meeting Group Options")
            }
        }
        .confirmationDialog(
            "Delete “\(pendingDeleteMeeting?.title ?? "Meeting")”?",
            isPresented: Binding(
                get: { pendingDeleteMeeting != nil },
                set: { if !$0 { pendingDeleteMeeting = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Meeting", role: .destructive) {
                if let m = pendingDeleteMeeting {
                    MeetingStoreActions.deleteMeeting(m, context: modelContext)
                }
                pendingDeleteMeeting = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteMeeting = nil }
        }
        .confirmationDialog(
            "Delete “\(group.name)”?",
            isPresented: $showDeleteGroupConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Group", role: .destructive) {
                modelContext.delete(group)
                try? modelContext.save()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

#if DEBUG
#Preview("Group Overview") {
    NavigationStack {
        GroupOverviewView(group: EasePreviewData.sampleGroup)
    }
    .modelContainer(EasePreviewData.container)
}
#endif

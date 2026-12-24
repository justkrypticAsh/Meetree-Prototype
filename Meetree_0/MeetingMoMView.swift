import SwiftData
import SwiftUI
import UIKit

enum MoMReaderSection: String, CaseIterable, Identifiable {
    case minutes = "Summary"
    case transcript = "Transcript"
    var id: String { rawValue }
}

private enum MinutesEditField: Identifiable {
    case header
    case summary
    case keyPoints
    case decisions
    case openQuestions
    case dependencies

    var id: String {
        switch self {
        case .header: return "header"
        case .summary: return "summary"
        case .keyPoints: return "keyPoints"
        case .decisions: return "decisions"
        case .openQuestions: return "openQuestions"
        case .dependencies: return "dependencies"
        }
    }
}

struct MeetingMoMView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MeetingGroup.updatedAt, order: .reverse) private var allGroups: [MeetingGroup]
    @Query(sort: \Meeting.createdAt, order: .reverse) private var allMeetings: [Meeting]

    @Bindable var meeting: Meeting
    @Binding var path: NavigationPath

    init(
        meeting: Meeting,
        path: Binding<NavigationPath> = .constant(NavigationPath()),
        onOpenShare: ((Meeting) -> Void)? = nil,
        onOpenSpeakerLabelling: ((Meeting) -> Void)? = nil,
        extraNotesAttachmentsContent: ((Meeting) -> AnyView)? = nil
    ) {
        self.meeting = meeting
        self._path = path
        self.onOpenShare = onOpenShare
        self.onOpenSpeakerLabelling = onOpenSpeakerLabelling
        self.extraNotesAttachmentsContent = extraNotesAttachmentsContent
    }

    @State private var readerTab: MoMReaderSection = .minutes
    @State private var copiedSummaryBanner = false
    @State private var copiedTranscriptBanner = false
    @State private var showAllActionItems = false
    @State private var showLinkSheet = false
    @State private var showShareSheet = false
    @State private var showParticipantsSheet = false
    @State private var showSpeakerLabellingSheet = false
    @State private var pendingLabelAfterAdd = false
    @State private var activeEditField: MinutesEditField?
    @State private var showDeleteConfirm = false
    @State private var activeSnippet: AudioSnippetItem?
    @State private var correctionTarget: CorrectionTarget?
    @State private var correctionDraft: String = ""
    @State private var isRevising = false
    @State private var errorMessage: String?
    @State private var navigatingMeeting: Meeting?

    var onOpenShare: ((Meeting) -> Void)?
    var onOpenSpeakerLabelling: ((Meeting) -> Void)?
    var extraNotesAttachmentsContent: ((Meeting) -> AnyView)?

    struct CorrectionTarget: Identifiable {
        let id = UUID()
        let itemType: String
        let originalText: String
    }

    private var needsSpeakerLabellingBanner: Bool {
        !meeting.participants.isEmpty && meeting.speakerMappings.isEmpty && !meeting.segments.isEmpty
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if let errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(EaseTokens.red)
                            Text(errorMessage)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(EaseTokens.red)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .easeCard(cornerRadius: 18)
                        .padding(.bottom, 14)
                    }

                    // Clean Editorial Header: Title + Group/Domain/Date/Venue + Inline Edit before Review & Save
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            Text(meeting.title)
                                .font(.title2.weight(.heavy))
                                .tracking(-0.6)
                                .foregroundStyle(EaseTokens.ink)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 8)

                            if !meeting.isReviewed {
                                editSectionPillButton {
                                    activeEditField = .header
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            Button {
                                EaseHaptics.tap()
                                showLinkSheet = true
                            } label: {
                                Label(
                                    meeting.group?.name ?? "Standalone · Link",
                                    systemImage: meeting.group == nil ? "link.badge.plus" : "folder.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(meeting.group == nil ? EaseTokens.inkSecondary : EaseTokens.coralDeep)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(meeting.group == nil ? EaseTokens.surfaceMuted : EaseTokens.coralSoft)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(meeting.group == nil ? "Link meeting to a group" : "Group \(meeting.group!.name), tap to relink or unlink")

                            if !meeting.domain.isEmpty && meeting.domain != "General" {
                                Text("·")
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                Text(meeting.domain)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(EaseTokens.ink)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(EaseTokens.surfaceMuted)
                                    .clipShape(Capsule())
                            }

                            Text("·")
                                .foregroundStyle(EaseTokens.inkSecondary)

                            Text(meeting.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(EaseTokens.inkSecondary)

                            if meeting.durationMs > 0 {
                                Text("· \(formatDuration(meeting.durationMs))")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                            }
                        }

                        if !meeting.venue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                                Text(meeting.venue)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.bottom, 16)

                    // First Interactive Card Below Title & Info: Native Add Participants Row
                    // For Quick Record (empty participants), tapping opens Add Participants and then auto-opens Speaker Labelling.
                    Button {
                        EaseHaptics.tap()
                        if meeting.participants.isEmpty && meeting.speakerMappings.isEmpty {
                            pendingLabelAfterAdd = true
                        }
                        showParticipantsSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            if meeting.participants.isEmpty {
                                HStack(spacing: -8) {
                                    ForEach(0..<2, id: \.self) { idx in
                                        Image(systemName: "person.fill")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(EaseTokens.inkSecondary)
                                            .frame(width: 30, height: 30)
                                            .background(EaseTokens.surfaceMuted)
                                            .clipShape(Circle())
                                            .overlay(Circle().stroke(EaseTokens.surface, lineWidth: 2))
                                            .zIndex(Double(10 - idx))
                                    }
                                }

                                Label("Add Participant", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                            } else {
                                HStack(spacing: -8) {
                                    ForEach(Array(meeting.participants.prefix(4).enumerated()), id: \.element.id) { idx, contact in
                                        Text(participantInitials(for: contact.name))
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 30, height: 30)
                                            .background(speakerColor(index: idx))
                                            .clipShape(Circle())
                                            .overlay(Circle().stroke(EaseTokens.surface, lineWidth: 2))
                                            .zIndex(Double(10 - idx))
                                    }
                                }

                                Text("\(meeting.participants.count) Participant\(meeting.participants.count == 1 ? "" : "s")")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EaseTokens.ink)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EaseTokens.inkSecondary.opacity(0.6))
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .easeCard(cornerRadius: 18)
                    .padding(.bottom, needsSpeakerLabellingBanner ? 12 : 16)

                    // Label Speakers Prompt Banner (shown right after participants are added)
                    if needsSpeakerLabellingBanner {
                        Button {
                            openSpeakerLabeller()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "waveform.and.person.filled")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 36, height: 36)
                                    .background(EaseTokens.lilacDeep)
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Label Speakers")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(EaseTokens.ink)
                                    Text("Match detected voices to \(meeting.participants.count) participant\(meeting.participants.count == 1 ? "" : "s").")
                                        .font(.caption)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .lineLimit(2)
                                }

                                Spacer()

                                Text("Label")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(EaseTokens.ink)
                                    .clipShape(Capsule())
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(Color(hex: 0xF8F2FF))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(EaseTokens.lilacDeep.opacity(0.28), lineWidth: 1)
                        )
                        .padding(.bottom, 16)
                    }

                    // Summary / Transcript Segmented Switcher
                    Picker("Minutes View", selection: $readerTab.animation(EaseTokens.springAnimation)) {
                        ForEach(MoMReaderSection.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 18)

                    if readerTab == .minutes {
                        minutesContent
                    } else {
                        transcriptContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("Minutes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    if let handler = onOpenShare {
                        handler(meeting)
                    } else {
                        showShareSheet = true
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(meeting.isReviewed ? EaseTokens.ink : EaseTokens.inkTertiary)
                }
                .buttonStyle(.plain)
                .tint(EaseTokens.ink)
                .disabled(!meeting.isReviewed)
                .accessibilityLabel("Share Minutes")
                .accessibilityHint(meeting.isReviewed ? "Opens PDF and encrypted link sharing" : "Tap Review & Save below to enable sharing")

                Menu {
                    if meeting.isReviewed {
                        Section("Edit Minutes") {
                            Button {
                                activeEditField = .header
                            } label: {
                                Label("Edit Title & Info", systemImage: "pencil")
                            }
                            Button {
                                activeEditField = .summary
                            } label: {
                                Label("Edit Summary", systemImage: "text.alignleft")
                            }
                            Button {
                                activeEditField = .keyPoints
                            } label: {
                                Label("Edit Key Takeaways", systemImage: "list.number")
                            }
                            Button {
                                activeEditField = .decisions
                            } label: {
                                Label("Edit Decisions", systemImage: "checkmark.circle")
                            }
                            Button {
                                activeEditField = .openQuestions
                            } label: {
                                Label("Edit Open Questions", systemImage: "questionmark.circle")
                            }
                            Button {
                                activeEditField = .dependencies
                            } label: {
                                Label("Edit Dependencies", systemImage: "link")
                            }
                        }

                        Divider()
                    } else {
                        Button {
                            activeEditField = .header
                        } label: {
                            Label("Rename / Edit Title", systemImage: "pencil")
                        }
                    }

                    Button {
                        showParticipantsSheet = true
                    } label: {
                        Label("Manage Participants", systemImage: "person.2")
                    }

                    Button {
                        openSpeakerLabeller()
                    } label: {
                        Label("Label Speakers", systemImage: "waveform.and.person.filled")
                    }

                    Button {
                        showLinkSheet = true
                    } label: {
                        Label("Link / Change Group", systemImage: "folder")
                    }

                    Divider()

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete Meeting", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                }
                .buttonStyle(.plain)
                .tint(EaseTokens.ink)
                .accessibilityLabel("Meeting options")
            }
        }
        .confirmationDialog("Delete \"\(meeting.title)\"?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete Meeting", role: .destructive) {
                MeetingStoreActions.deleteMeeting(meeting, context: modelContext)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $activeSnippet) { snippet in
            AudioSnippetSheetView(snippet: snippet)
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheetView(meeting: meeting)
        }
        .sheet(isPresented: $showSpeakerLabellingSheet) {
            SpeakerLabellingSheet(meeting: meeting)
        }
        .sheet(isPresented: $showParticipantsSheet, onDismiss: {
            if pendingLabelAfterAdd {
                pendingLabelAfterAdd = false
                if !meeting.participants.isEmpty && meeting.speakerMappings.isEmpty {
                    openSpeakerLabeller()
                }
            }
        }) {
            MeetingParticipantsEditorSheet(meeting: meeting)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showLinkSheet) {
            GroupLinkPickerSheet(meeting: meeting)
        }
        .sheet(item: $activeEditField) { field in
            MinutesFieldEditorSheet(meeting: meeting, field: field)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $correctionTarget) { target in
            NavigationStack {
                Form {
                    Section("Original") {
                        Text(target.originalText)
                            .foregroundStyle(.secondary)
                    }
                    Section("Correction (leave blank to remove)") {
                        TextEditor(text: $correctionDraft)
                            .frame(minHeight: 100)
                    }
                }
                .navigationTitle("Fix Extraction")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { correctionTarget = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isRevising ? "Saving…" : "Save") {
                            saveCorrection(target: target)
                        }
                        .disabled(isRevising)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .navigationDestination(item: $navigatingMeeting) { target in
            MeetingMoMView(meeting: target, path: $path)
        }
    }

    // MARK: - Editorial Summary & Minutes Content
    @ViewBuilder
    private var minutesContent: some View {
        aiSuggestionSection
        connectionsSection
        agendaAndSummarySection
        importantActionItemsDisclosureSection
        decisionsSection
        keyTakeawaysSection
        openQuestionsSection
        dependenciesSection
        briefAndNotesSection
        reviewAndSaveSection
    }

    @ViewBuilder
    private var aiSuggestionSection: some View {
        if meeting.group == nil,
           let suggestedId = meeting.aiSuggestedGroupId,
           let suggestedGroup = allGroups.first(where: { $0.id == suggestedId }) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Suggested Group: \(suggestedGroup.name)", systemImage: "sparkles")
                    .font(.subheadline.bold())
                    .foregroundStyle(EaseTokens.coralDeep)
                if let reason = meeting.aiSuggestionReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(EaseTokens.inkSecondary)
                }
                HStack {
                    Button("Link Now") {
                        EaseHaptics.done()
                        MemoryCoordinator.linkMeeting(meeting, to: suggestedGroup, context: modelContext)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(EaseTokens.coral)
                    .controlSize(.small)

                    Button("Dismiss") {
                        meeting.aiSuggestedGroupId = nil
                        meeting.aiSuggestionReason = nil
                        try? modelContext.save()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .easeCard(cornerRadius: 20)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private var connectionsSection: some View {
        if meeting.group != nil && !meeting.connections.isEmpty {
            SectionHeaderRow(title: "Connections", trailingText: "\(meeting.connections.count)", trailingColor: EaseTokens.coralDeep)
            VStack(spacing: 10) {
                ForEach(meeting.connections) { conn in
                    Button {
                        if let target = allMeetings.first(where: { $0.id == conn.with_meeting_id }) {
                            navigatingMeeting = target
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                EaseChip(text: conn.type, style: conn.type == "CONTRADICTS" ? .coral : (conn.type == "UPDATES" ? .amber : .green))
                                Spacer()
                                Text(formatMs(conn.time_ms))
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(EaseTokens.inkSecondary)
                            }
                            Text(conn.note)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(EaseTokens.ink)
                                .multilineTextAlignment(.leading)
                            Text("“\(conn.evidence)”")
                                .font(.caption)
                                .italic()
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .easeCard(cornerRadius: 20)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 20)
        }
    }

    @ViewBuilder
    private var agendaAndSummarySection: some View {
        // 1. Agenda Card (Always shown before Summary)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle.portrait.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(EaseTokens.coralDeep)
                    .frame(width: 24, height: 24)
                    .background(EaseTokens.coralSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text("Agenda")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(EaseTokens.ink)

                Spacer()

                if !meeting.agendaPoints.isEmpty {
                    Text("\(meeting.agendaPoints.count) \(meeting.agendaPoints.count == 1 ? "point" : "points")")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(EaseTokens.inkSecondary)
                }

                if !meeting.isReviewed {
                    editSectionPillButton { activeEditField = .header }
                }
            }

            if meeting.agendaPoints.isEmpty {
                Text("No preset agenda for this session.")
                    .font(.subheadline)
                    .foregroundStyle(EaseTokens.inkSecondary)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(meeting.agendaPoints.enumerated()), id: \.offset) { _, point in
                        HStack(alignment: .top, spacing: 9) {
                            Circle()
                                .fill(EaseTokens.coral)
                                .frame(width: 6, height: 6)
                                .padding(.top, 6)

                            Text(point)
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .easeCard(cornerRadius: 20)
        .padding(.bottom, 12)

        // 2. Warm Coral-tinted Summary Card
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Summary")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(EaseTokens.ink)

                Spacer()

                if !meeting.isReviewed {
                    editSectionPillButton { activeEditField = .summary }
                }

                Button {
                    UIPasteboard.general.string = meeting.summary
                    withAnimation(EaseTokens.springAnimation) { copiedSummaryBanner = true }
                    EaseHaptics.done()
                    Task {
                        try? await Task.sleep(for: .seconds(1.8))
                        withAnimation(EaseTokens.springAnimation) { copiedSummaryBanner = false }
                    }
                } label: {
                    Label(copiedSummaryBanner ? "Copied" : "Copy", systemImage: copiedSummaryBanner ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(copiedSummaryBanner ? EaseTokens.green : EaseTokens.inkSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(EaseTokens.surfaceMuted)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Text(meeting.summary.isEmpty ? "No summary extracted." : meeting.summary)
                .font(.subheadline)
                .lineSpacing(4.5)
                .foregroundStyle(EaseTokens.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xFFF7F4), Color(hex: 0xFFFFFF)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(EaseTokens.coral.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 10, x: 0, y: 4)
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private var keyTakeawaysSection: some View {
        if !meeting.keyPoints.isEmpty || !meeting.isReviewed {
            sectionHeaderWithEdit(
                title: "Key Takeaways",
                count: meeting.keyPoints.count,
                countColor: EaseTokens.lilacDeep,
                field: .keyPoints
            )

            if meeting.keyPoints.isEmpty {
                emptyEditableSectionCard("No key points yet. Tap Edit to add one.") {
                    activeEditField = .keyPoints
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(meeting.keyPoints.enumerated()), id: \.offset) { idx, point in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "text.quote")
                                .font(.caption2.bold())
                                .foregroundStyle(EaseTokens.lilacDeep)
                                .frame(width: 24, height: 24)
                                .background(EaseTokens.lilacSoft)
                                .clipShape(Circle())
                                .padding(.top, 1)

                            Text(point)
                                .font(.subheadline.weight(.medium))
                                .lineSpacing(3)
                                .foregroundStyle(EaseTokens.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .padding(16)
                        .contextMenu {
                            Button("Edit Section", systemImage: "pencil") { activeEditField = .keyPoints }
                            Button("This is wrong", systemImage: "exclamationmark.bubble") {
                                beginCorrection(type: "key_point", original: point)
                            }
                        }

                        if idx < meeting.keyPoints.count - 1 {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
                .easeCard(cornerRadius: 20)
                .padding(.bottom, 20)
            }
        }
    }

    @ViewBuilder
    private var decisionsSection: some View {
        if !meeting.decisions.isEmpty || !meeting.isReviewed {
            sectionHeaderWithEdit(
                title: "Decisions",
                count: meeting.decisions.count,
                countColor: EaseTokens.green,
                field: .decisions
            )

            if meeting.decisions.isEmpty {
                emptyEditableSectionCard("No decisions extracted. Tap Edit to add one.") {
                    activeEditField = .decisions
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(meeting.decisions.enumerated()), id: \.element.id) { idx, dec in
                        extractedRow(
                            icon: "checkmark",
                            iconColor: EaseTokens.green,
                            iconBg: EaseTokens.greenSoft,
                            text: dec.text,
                            evidence: dec.evidence,
                            timeMs: dec.time_ms,
                            uncertain: dec.uncertain,
                            itemType: "decision",
                            field: .decisions
                        )
                        if idx < meeting.decisions.count - 1 {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
                .easeCard(cornerRadius: 20)
                .padding(.bottom, 20)
            }
        }
    }

    @ViewBuilder
    private var openQuestionsSection: some View {
        if !meeting.openQuestions.isEmpty || !meeting.isReviewed {
            sectionHeaderWithEdit(
                title: "Open Questions",
                count: meeting.openQuestions.count,
                countColor: EaseTokens.coralDeep,
                field: .openQuestions
            )

            if meeting.openQuestions.isEmpty {
                emptyEditableSectionCard("No open questions. Tap Edit to add one.") {
                    activeEditField = .openQuestions
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(meeting.openQuestions.enumerated()), id: \.element.id) { idx, q in
                        extractedRow(
                            icon: "questionmark",
                            iconColor: EaseTokens.coralDeep,
                            iconBg: EaseTokens.coralSoft,
                            text: q.text,
                            evidence: q.evidence,
                            timeMs: q.time_ms,
                            uncertain: q.uncertain,
                            itemType: "open_question",
                            field: .openQuestions
                        )
                        if idx < meeting.openQuestions.count - 1 {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
                .easeCard(cornerRadius: 20)
                .padding(.bottom, 20)
            }
        }
    }

    @ViewBuilder
    private var dependenciesSection: some View {
        if !meeting.dependencies.isEmpty || !meeting.isReviewed {
            sectionHeaderWithEdit(
                title: "Dependencies",
                count: meeting.dependencies.count,
                countColor: EaseTokens.coralDeep,
                field: .dependencies
            )

            if meeting.dependencies.isEmpty {
                emptyEditableSectionCard("No dependencies extracted. Tap Edit to add one.") {
                    activeEditField = .dependencies
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(meeting.dependencies.enumerated()), id: \.element.id) { idx, dep in
                        extractedRow(
                            icon: "list.bullet.clipboard",
                            iconColor: EaseTokens.coralDeep,
                            iconBg: EaseTokens.coralSoft,
                            text: dep.waiting_person.isEmpty ? dep.description : "\(dep.waiting_person) waiting on \(dep.blocking_person): \(dep.description)",
                            evidence: dep.evidence,
                            timeMs: dep.time_ms,
                            uncertain: dep.uncertain,
                            itemType: "dependency",
                            rawOriginal: dep.description,
                            field: .dependencies
                        )
                        if idx < meeting.dependencies.count - 1 {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
                .easeCard(cornerRadius: 20)
                .padding(.bottom, 20)
            }
        }
    }

    @ViewBuilder
    private var briefAndNotesSection: some View {
        if !meeting.brief60_90s.isEmpty {
            SectionHeaderRow(title: "60–90s Audio Brief")
            SpeechBriefPlayerView(script: meeting.brief60_90s, title: meeting.title)
                .padding(.bottom, 16)
        }

        MeetingNotesAttachmentsSection(meeting: meeting)
            .padding(.bottom, 16)
    }

    @ViewBuilder
    private var importantActionItemsDisclosureSection: some View {
        let allItems = meeting.actionItems
            .filter { $0.status != "not_relevant" }
            .sorted { lhs, rhs in
                if lhs.isOpen != rhs.isOpen { return lhs.isOpen }
                if lhs.important != rhs.important { return lhs.important }
                return lhs.createdAt < rhs.createdAt
            }
        let openCount = allItems.filter(\.isOpen).count
        let currentOwner = AppSettings.currentOwnerDisplayName

        VStack(alignment: .leading, spacing: 0) {
            Button {
                EaseHaptics.tap()
                path.append(EaseRoute.actionItems(meeting))
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checklist")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(EaseTokens.lilacDeep)
                        .frame(width: 26, height: 26)
                        .background(EaseTokens.lilacSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    Text("Action Items")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(EaseTokens.ink)

                    Spacer()

                    if !allItems.isEmpty {
                        Text(openCount > 0 ? "\(openCount) open" : "All done")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(openCount > 0 ? EaseTokens.lilacDeep : EaseTokens.green)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(openCount > 0 ? EaseTokens.lilacSoft : EaseTokens.greenSoft)
                            .clipShape(Capsule())
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(EaseTokens.inkTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 16)

            if allItems.isEmpty {
                HStack {
                    Text("No action items captured for this meeting.")
                        .font(.subheadline)
                        .foregroundStyle(EaseTokens.inkSecondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            } else {
                let visibleItems = showAllActionItems ? allItems : Array(allItems.prefix(4))
                VStack(spacing: 0) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { idx, item in
                        let isDone = item.status == "done"
                        let isMine = item.owner == currentOwner || item.owner == "Me"
                        Button {
                            EaseHaptics.tap()
                            path.append(EaseRoute.taskDetail(meetingId: meeting.id, actionId: item.id))
                        } label: {
                            HStack(alignment: .top, spacing: 11) {
                                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isDone ? EaseTokens.green : EaseTokens.lilacDeep)
                                    .padding(.top, 1)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.text)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(isDone ? EaseTokens.inkSecondary : EaseTokens.ink)
                                        .strikethrough(isDone)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)

                                    HStack(spacing: 6) {
                                        Text(isMine ? "Assigned to you · by \(item.assignedBy)" : "Assigned to \(item.owner)")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(EaseTokens.inkSecondary)

                                        if item.important && !isDone {
                                            Text("· Important")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(EaseTokens.coralDeep)
                                        }
                                    }
                                }

                                Spacer(minLength: 6)

                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(EaseTokens.inkTertiary)
                                    .padding(.top, 4)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < visibleItems.count - 1 {
                            Divider().padding(.leading, 44)
                        }
                    }

                    if allItems.count > 4 {
                        Divider().padding(.leading, 16)

                        Button {
                            EaseHaptics.tap()
                            withAnimation(EaseTokens.springAnimation) {
                                showAllActionItems.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(showAllActionItems ? "Show fewer" : "View all \(allItems.count) tasks")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(EaseTokens.coralDeep)

                                Spacer()

                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                                    .rotationEffect(.degrees(showAllActionItems ? 180 : 0))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .easeCard(cornerRadius: 20)
        .padding(.bottom, 20)
    }

    // Bottom button: ONLY "Review & Save" when unreviewed (and immediately opens Share sheet).
    // ZERO bottom "Done" or bottom "Share" button when already reviewed!
    @ViewBuilder
    private var reviewAndSaveSection: some View {
        if !meeting.isReviewed {
            Button {
                EaseHaptics.done()
                meeting.isReviewed = true
                try? modelContext.save()
                if let handler = onOpenShare {
                    handler(meeting)
                } else {
                    showShareSheet = true
                }
            } label: {
                Text("Review & Save")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(EaseTokens.ink)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    // MARK: - Verbatim Timestamped Transcript Tab
    @ViewBuilder
    private var transcriptContent: some View {
        HStack {
            SectionHeaderRow(title: "Full Transcript", trailingText: "\(meeting.segments.count)")
            Spacer()
            if !meeting.segments.isEmpty {
                Button {
                    let full = meeting.segments.map { seg in
                        let speaker = meeting.displaySpeakerName(for: seg.speaker_label)
                        return "[\(formatMs(seg.start_ms))] \(speaker): \(seg.text)"
                    }.joined(separator: "\n")
                    UIPasteboard.general.string = full
                    copiedTranscriptBanner = true
                    EaseHaptics.done()
                } label: {
                    Label(copiedTranscriptBanner ? "Copied" : "Copy All", systemImage: copiedTranscriptBanner ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(copiedTranscriptBanner ? EaseTokens.green : EaseTokens.inkSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(EaseTokens.surfaceMuted)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 8)

        if meeting.segments.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "text.alignleft")
                    .font(.title2)
                    .foregroundStyle(EaseTokens.inkSecondary)
                Text("Transcript Unavailable")
                    .font(.headline)
                    .foregroundStyle(EaseTokens.ink)
                Text("No speech segments were saved for this recording.")
                    .font(.subheadline)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .easeCard()
        } else {
            VStack(spacing: 10) {
                ForEach(meeting.segments) { seg in
                    let resolvedSpeaker = meeting.displaySpeakerName(for: seg.speaker_label)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            EaseChip(text: formatMs(seg.start_ms), style: .coral)
                            EaseChip(text: resolvedSpeaker, style: .lilac)
                            Spacer()
                            Button {
                                activeSnippet = AudioSnippetItem(
                                    title: meeting.title,
                                    quoteText: seg.text,
                                    speaker: resolvedSpeaker,
                                    startMs: seg.start_ms,
                                    endMs: max(seg.end_ms, seg.start_ms + 5000),
                                    audioURL: meeting.audioURL
                                )
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.caption2.bold())
                                    .padding(8)
                                    .background(EaseTokens.coralSoft)
                                    .foregroundStyle(EaseTokens.coralDeep)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Play segment at \(formatMs(seg.start_ms))")
                        }

                        Text(seg.text)
                            .font(.subheadline)
                            .lineSpacing(3)
                            .foregroundStyle(EaseTokens.ink)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .easeCard(cornerRadius: 20)
                }
            }
        }
    }

    // MARK: - Section & Row Helpers
    @ViewBuilder
    private func sectionHeaderWithEdit(
        title: String,
        count: Int,
        countColor: Color,
        field: MinutesEditField
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(EaseTokens.inkSecondary)

            if count > 0 {
                Text("\(count)")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(countColor)
            }

            Spacer()

            if !meeting.isReviewed {
                editSectionPillButton { activeEditField = field }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    private func editSectionPillButton(action: @escaping () -> Void) -> some View {
        Button(action: {
            EaseHaptics.tap()
            action()
        }) {
            Label("Edit", systemImage: "pencil")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(EaseTokens.inkSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(EaseTokens.surfaceMuted)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func emptyEditableSectionCard(_ text: String, onEdit: @escaping () -> Void) -> some View {
        Button(action: onEdit) {
            HStack {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(EaseTokens.inkSecondary)
                Spacer()
                Image(systemName: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EaseTokens.coralDeep)
            }
            .padding(14)
            .easeCard(cornerRadius: 18)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 16)
    }

    private func extractedRow(
        icon: String,
        iconColor: Color,
        iconBg: Color,
        text: String,
        evidence: String,
        timeMs: Int,
        uncertain: Bool,
        itemType: String,
        rawOriginal: String? = nil,
        field: MinutesEditField
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(iconColor)
                    .frame(width: 24, height: 24)
                    .background(iconBg)
                    .clipShape(Circle())
                    .padding(.top, 1)

                Text(text)
                    .font(.subheadline.weight(.medium))
                    .lineSpacing(3)
                    .foregroundStyle(EaseTokens.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer()

                if meeting.audioURL != nil {
                    Button {
                        activeSnippet = AudioSnippetItem(
                            title: text,
                            quoteText: evidence,
                            speaker: "Meeting",
                            startMs: timeMs,
                            endMs: timeMs + 8000,
                            audioURL: meeting.audioURL
                        )
                    } label: {
                        Image(systemName: "waveform")
                            .font(.caption2.weight(.semibold))
                            .padding(6)
                            .background(EaseTokens.surfaceMuted)
                            .foregroundStyle(EaseTokens.inkSecondary)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 8) {
                    Text("“\(evidence)”")
                        .font(.caption)
                        .italic()
                        .foregroundStyle(EaseTokens.inkSecondary)
                    Spacer()
                    Text(formatMs(timeMs))
                        .font(.caption2.monospaced())
                        .foregroundStyle(EaseTokens.inkTertiary)
                }
                .padding(.leading, 36)
            }

            if uncertain {
                EaseChip(text: "Uncertain · verify", style: .amber)
                    .padding(.leading, 36)
            }
        }
        .padding(16)
        .contextMenu {
            Button("Edit Section", systemImage: "pencil") { activeEditField = field }
            Button("This is wrong", systemImage: "exclamationmark.bubble") {
                beginCorrection(type: itemType, original: rawOriginal ?? text)
            }
        }
    }

    private func openSpeakerLabeller() {
        if let handler = onOpenSpeakerLabelling {
            handler(meeting)
        } else {
            showSpeakerLabellingSheet = true
        }
    }

    private func beginCorrection(type: String, original: String) {
        correctionDraft = original
        correctionTarget = CorrectionTarget(itemType: type, originalText: original)
    }

    private func saveCorrection(target: CorrectionTarget) {
        isRevising = true
        errorMessage = nil
        Task {
            do {
                try await MemoryCoordinator.applyCorrection(
                    meeting: meeting,
                    itemType: target.itemType,
                    originalText: target.originalText,
                    correctedText: correctionDraft,
                    context: modelContext
                )
                isRevising = false
                correctionTarget = nil
                EaseHaptics.done()
            } catch {
                isRevising = false
                errorMessage = "Could not update group brief: \(error.localizedDescription)"
            }
        }
    }

    private func participantInitials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
        return letters.isEmpty ? "ME" : letters
    }

    private func speakerColor(index: Int) -> Color {
        switch index % 3 {
        case 0: return EaseTokens.coral
        case 1: return EaseTokens.lilacDeep
        default: return EaseTokens.green
        }
    }

    private func formatDuration(_ ms: Int) -> String {
        let s = max(0, ms / 1000)
        return "\(s / 60)m \(s % 60)s"
    }

    private func formatMs(_ ms: Int) -> String {
        let s = max(0, ms / 1000)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// -------------------------------------------------------------
// Participants Adder Sheet (Quick Record -> Add Participants -> Auto Label Speakers)
// -------------------------------------------------------------
private struct MeetingParticipantsEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var meeting: Meeting

    @State private var participants: [ParticipantContact] = []
    @State private var newName = ""
    @State private var newEmail = ""
    @State private var newPhone = ""

    private let quickContacts = ["Ashish Sharma", "Priya Nair", "Rohan Verma", "Kabir Malhotra", "Neha Joshi"]

    var body: some View {
        NavigationStack {
            Form {
                if !participants.isEmpty {
                    Section("In This Meeting (\(participants.count))") {
                        ForEach(participants) { p in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.body.weight(.medium))
                                if !p.email.isEmpty || !p.phone.isEmpty {
                                    Text([p.email, p.phone].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { participants.remove(atOffsets: $0) }
                    }
                }

                Section("Add Participant") {
                    TextField("Participant Name", text: $newName)
                    TextField("Email (optional)", text: $newEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    TextField("Phone (optional)", text: $newPhone)
                        .keyboardType(.phonePad)

                    Button("Add") {
                        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        participants.append(ParticipantContact(name: clean, phone: newPhone, email: newEmail))
                        newName = ""; newEmail = ""; newPhone = ""
                        EaseHaptics.selection()
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Quick Add") {
                    ForEach(quickContacts, id: \.self) { name in
                        let added = participants.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                        Button {
                            if !added {
                                participants.append(ParticipantContact(name: name))
                                EaseHaptics.selection()
                            }
                        } label: {
                            HStack {
                                Text(name)
                                    .foregroundStyle(EaseTokens.ink)
                                Spacer()
                                if added {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(EaseTokens.green)
                                } else {
                                    Image(systemName: "plus")
                                        .foregroundStyle(EaseTokens.coralDeep)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Participants")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        meeting.participants = participants
                        try? modelContext.save()
                        EaseHaptics.done()
                        dismiss()
                    }
                }
            }
            .onAppear {
                participants = meeting.participants
            }
        }
    }
}

// -------------------------------------------------------------
// Minutes Section Editor Sheet (Edit Title, Summary, Key Points, Decisions, Questions, Dependencies)
// -------------------------------------------------------------
private struct MinutesFieldEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var meeting: Meeting
    let field: MinutesEditField

    @State private var titleDraft = ""
    @State private var agendaDraft = ""
    @State private var venueDraft = ""
    @State private var summaryDraft = ""
    @State private var itemsDraft: [String] = []
    @State private var newItemText = ""

    private var sheetTitle: String {
        switch field {
        case .header: return "Edit Title & Info"
        case .summary: return "Edit Summary"
        case .keyPoints: return "Edit Key Takeaways"
        case .decisions: return "Edit Decisions"
        case .openQuestions: return "Edit Open Questions"
        case .dependencies: return "Edit Dependencies"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch field {
                case .header:
                    Section("Meeting Details") {
                        TextField("Title", text: $titleDraft)
                        TextField("Agenda (optional)", text: $agendaDraft, axis: .vertical)
                            .lineLimit(2...5)
                        TextField("Venue (optional)", text: $venueDraft)
                    }

                case .summary:
                    Section("Executive Summary") {
                        TextEditor(text: $summaryDraft)
                            .frame(minHeight: 160)
                    }

                case .keyPoints, .decisions, .openQuestions, .dependencies:
                    Section("Items (\(itemsDraft.count))") {
                        ForEach(itemsDraft.indices, id: \.self) { idx in
                            TextField("Item", text: $itemsDraft[idx], axis: .vertical)
                                .lineLimit(1...4)
                        }
                        .onDelete { itemsDraft.remove(atOffsets: $0) }
                    }

                    Section("Add New") {
                        TextField("Enter new item…", text: $newItemText, axis: .vertical)
                            .lineLimit(1...3)
                        Button("Add Item") {
                            let clean = newItemText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            itemsDraft.append(clean)
                            newItemText = ""
                        }
                        .disabled(newItemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveChanges() }
                }
            }
            .onAppear { loadDraft() }
        }
    }

    private func loadDraft() {
        switch field {
        case .header:
            titleDraft = meeting.title
            agendaDraft = meeting.agenda
            venueDraft = meeting.venue
        case .summary:
            summaryDraft = meeting.summary
        case .keyPoints:
            itemsDraft = meeting.keyPoints
        case .decisions:
            itemsDraft = meeting.decisions.map(\.text)
        case .openQuestions:
            itemsDraft = meeting.openQuestions.map(\.text)
        case .dependencies:
            itemsDraft = meeting.dependencies.map(\.description)
        }
    }

    private func saveChanges() {
        let cleanedList = itemsDraft
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        switch field {
        case .header:
            let t = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { meeting.title = t }
            meeting.agenda = agendaDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            meeting.venue = venueDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        case .summary:
            meeting.summary = summaryDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        case .keyPoints:
            meeting.keyPoints = cleanedList

        case .decisions:
            let old = meeting.decisions
            meeting.decisions = cleanedList.enumerated().map { idx, text in
                if idx < old.count {
                    var updated = old[idx]
                    updated.text = text
                    return updated
                }
                return DecisionDTO(text: text, evidence: "Edited by user", time_ms: 0, uncertain: false)
            }
            if let g = meeting.group {
                g.decisions = cleanedList
                g.updatedAt = Date()
            }

        case .openQuestions:
            let old = meeting.openQuestions
            meeting.openQuestions = cleanedList.enumerated().map { idx, text in
                if idx < old.count {
                    var updated = old[idx]
                    updated.text = text
                    return updated
                }
                return OpenQuestionDTO(text: text, evidence: "Edited by user", time_ms: 0, uncertain: false)
            }
            if let g = meeting.group {
                g.openQuestions = cleanedList
                g.updatedAt = Date()
            }

        case .dependencies:
            let old = meeting.dependencies
            meeting.dependencies = cleanedList.enumerated().map { idx, text in
                if idx < old.count {
                    var updated = old[idx]
                    updated.description = text
                    return updated
                }
                return DependencyDTO(waiting_person: "", blocking_person: "", description: text, evidence: "Edited by user", time_ms: 0, uncertain: false)
            }
        }

        try? modelContext.save()
        EaseHaptics.done()
        dismiss()
    }
}

// -------------------------------------------------------------
// Group Link / Unlink / Relink Picker Sheet
// -------------------------------------------------------------
struct GroupLinkPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MeetingGroup.updatedAt, order: .reverse) private var groups: [MeetingGroup]
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    @Bindable var meeting: Meeting
    @State private var newGroupName = ""

    private var standaloneMeetings: [Meeting] {
        meetings.filter { $0.group == nil && $0.id != meeting.id && $0.processingStatus == "completed" }
    }

    var body: some View {
        NavigationStack {
            List {
                if meeting.group != nil {
                    Section {
                        Button("Unlink from Current Group", role: .destructive) {
                            MemoryCoordinator.unlinkMeeting(meeting, context: modelContext)
                            dismiss()
                        }
                    }
                }

                if !groups.isEmpty {
                    Section("Link to Existing Group") {
                        ForEach(groups) { group in
                            Button {
                                MemoryCoordinator.relinkMeeting(meeting, to: group, context: modelContext)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(group.name).font(.headline)
                                        Text("\(group.meetings.count) meeting(s)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if meeting.group?.id == group.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(EaseTokens.coralDeep)
                                    }
                                }
                            }
                        }
                    }
                }

                if !standaloneMeetings.isEmpty {
                    Section("Or Group with a Standalone Meeting") {
                        ForEach(standaloneMeetings) { other in
                            Button {
                                _ = MemoryCoordinator.linkMeetingsIntoNewGroup(
                                    first: other,
                                    second: meeting,
                                    groupName: newGroupName.isEmpty ? other.title : newGroupName,
                                    context: modelContext
                                )
                                dismiss()
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(other.title).font(.body.weight(.medium))
                                    Text(other.createdAt.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Create New Group") {
                    TextField("Group Name", text: $newGroupName)
                    Button("Create & Link") {
                        let g = MeetingGroup(
                            name: newGroupName.trimmingCharacters(in: .whitespacesAndNewlines),
                            summary: meeting.summary
                        )
                        modelContext.insert(g)
                        MemoryCoordinator.linkMeeting(meeting, to: g, context: modelContext)
                        dismiss()
                    }
                    .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Link Meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

#if DEBUG
#Preview("Meeting MoM") {
    NavigationStack {
        MeetingMoMView(meeting: EasePreviewData.sampleMeeting)
    }
    .modelContainer(EasePreviewData.container)
}

#Preview("Link Picker Sheet") {
    GroupLinkPickerSheet(meeting: EasePreviewData.sampleMeeting)
        .modelContainer(EasePreviewData.container)
}
#endif

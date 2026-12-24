import SwiftData
import SwiftUI

struct NewMeetingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MeetingGroup.updatedAt, order: .reverse) private var groups: [MeetingGroup]
    @Query(sort: \Meeting.createdAt, order: .reverse) private var existingMeetings: [Meeting]

    @State private var title: String = ""
    @State private var agenda: String = ""
    @State private var venue: String = ""
    @State private var domain: String = "General"
    @State private var participants: [ParticipantContact] = []

    @State private var showParticipantsSheet = false
    @State private var pName = ""
    @State private var pPhone = ""
    @State private var pEmail = ""
    @State private var pAlias = ""

    @State private var linkTargetToken: String = "" // "" = None, "group:<id>", "meeting:<id>"
    @State private var newGroupNameForStandalone: String = ""
    @State private var scheduleDate: Date = Date().addingTimeInterval(3600)
    @State private var isScheduling = false
    @State private var scheduleError: String?

    var onStartRecording: (Meeting) -> Void
    var onPickAudioImport: (() -> Void)? = nil

    private let domains = ["General", "Engineering", "Design", "Finance", "Marketing", "Product", "Startup", "Consulting", "Research"]
    private let quickVenues = ["Conference Room", "Google Meet", "Zoom"]

    private var hasAnyExistingMeetings: Bool {
        !existingMeetings.isEmpty
    }

    private var standaloneMeetings: [Meeting] {
        existingMeetings.filter { $0.group == nil && $0.processingStatus == "completed" }
    }

    private var linkSelectionLabel: String {
        if linkTargetToken.isEmpty { return "None" }
        if linkTargetToken.hasPrefix("group:") {
            let gid = String(linkTargetToken.dropFirst("group:".count))
            return groups.first(where: { $0.id == gid })?.name ?? "Group"
        }
        if linkTargetToken.hasPrefix("meeting:") {
            let mid = String(linkTargetToken.dropFirst("meeting:".count))
            return standaloneMeetings.first(where: { $0.id == mid })?.title ?? "Meeting"
        }
        return "None"
    }

    private var participantsSummary: String {
        if participants.isEmpty { return "Add" }
        let names = participants.prefix(2).map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        if participants.count > 2 {
            return "\(names.joined(separator: ", ")) +\(participants.count - 2)"
        }
        return names.joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Title & Structured Agenda Card (Exact Meetree_IOS MeetingTitleAgendaCard)
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Meeting Title")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.6)
                                    .textCase(.uppercase)
                                    .foregroundStyle(EaseTokens.inkSecondary)

                                TextField("e.g. Q4 Product Roadmap Review", text: $title)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(EaseTokens.ink)
                            }

                            Divider()

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "list.bullet.rectangle.portrait.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EaseTokens.coralDeep)

                                    Text("Agenda")
                                        .font(.system(size: 11, weight: .bold))
                                        .tracking(0.6)
                                        .textCase(.uppercase)
                                        .foregroundStyle(EaseTokens.inkSecondary)

                                    Spacer()

                                    Text("One point per line")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(EaseTokens.inkTertiary)
                                }

                                TextField("Add talking points, decisions, or goals…", text: $agenda, axis: .vertical)
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.ink)
                                    .lineLimit(2...5)
                                    .padding(12)
                                    .background(EaseTokens.surfaceSubtle)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(EaseTokens.border, lineWidth: 0.75)
                                    )
                            }
                        }
                        .padding(16)
                        .easeCard(cornerRadius: 22)

                        // 2-Column Segmented Date & Time Tiles (Exact Meetree_IOS MeetingDateTimeTiles)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    Image(systemName: "calendar")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(EaseTokens.coralDeep)
                                    Text("Date")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .tracking(0.6)
                                        .textCase(.uppercase)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                }

                                DatePicker("Date", selection: $scheduleDate, displayedComponents: .date)
                                    .labelsHidden()
                                    .tint(EaseTokens.coralDeep)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(EaseTokens.surfaceSubtle)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(EaseTokens.border, lineWidth: 0.75)
                            )

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    Image(systemName: "clock.fill")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(EaseTokens.amber)
                                    Text("Time")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .tracking(0.6)
                                        .textCase(.uppercase)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                }

                                DatePicker("Time", selection: $scheduleDate, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .tint(EaseTokens.coralDeep)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(EaseTokens.surfaceSubtle)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(EaseTokens.border, lineWidth: 0.75)
                            )
                        }
                        .padding(12)
                        .easeCard(cornerRadius: 22)

                        // Grouped Details Card (Venue, Participants, Link to, Domain)
                        VStack(spacing: 0) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(EaseTokens.amber)
                                        .frame(width: 28, height: 28)
                                        .background(EaseTokens.amberSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Text("Venue")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)

                                    TextField("Room, address, or link", text: $venue)
                                        .font(.subheadline)
                                        .foregroundStyle(EaseTokens.ink)
                                        .multilineTextAlignment(.trailing)
                                }

                                if venue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(quickVenues, id: \.self) { option in
                                                Button {
                                                    venue = option
                                                } label: {
                                                    Text(option)
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(EaseTokens.inkSecondary)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(EaseTokens.surfaceSubtle)
                                                        .clipShape(Capsule())
                                                        .overlay(
                                                            Capsule()
                                                                .stroke(EaseTokens.border, lineWidth: 0.75)
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.leading, 40)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)

                            Divider().padding(.leading, 54)

                            Button {
                                EaseHaptics.tap()
                                showParticipantsSheet = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "person.2.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(EaseTokens.lilacDeep)
                                        .frame(width: 28, height: 28)
                                        .background(EaseTokens.lilacSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Text("Participants")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)

                                    Spacer()

                                    if !participants.isEmpty {
                                        AvatarStack(participants: participants.map(\.name), borderColor: EaseTokens.surface)
                                    }

                                    Text(participantsSummary)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .lineLimit(1)

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EaseTokens.inkTertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if hasAnyExistingMeetings {
                                Divider().padding(.leading, 54)

                                HStack(spacing: 12) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(EaseTokens.green)
                                        .frame(width: 28, height: 28)
                                        .background(EaseTokens.greenSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Text("Link to")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)

                                    Spacer()

                                    Menu {
                                        Button {
                                            linkTargetToken = ""
                                        } label: {
                                            if linkTargetToken.isEmpty {
                                                Label("None", systemImage: "checkmark")
                                            } else {
                                                Text("None")
                                            }
                                        }

                                        if !groups.isEmpty {
                                            Section("Existing Groups") {
                                                ForEach(groups) { g in
                                                    Button {
                                                        linkTargetToken = "group:\(g.id)"
                                                    } label: {
                                                        if linkTargetToken == "group:\(g.id)" {
                                                            Label(g.name, systemImage: "checkmark")
                                                        } else {
                                                            Text(g.name)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        if !standaloneMeetings.isEmpty {
                                            Section("Previous Standalone Meetings") {
                                                ForEach(standaloneMeetings) { m in
                                                    Button {
                                                        linkTargetToken = "meeting:\(m.id)"
                                                    } label: {
                                                        if linkTargetToken == "meeting:\(m.id)" {
                                                            Label(m.title, systemImage: "checkmark")
                                                        } else {
                                                            Text(m.title)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(linkSelectionLabel)
                                                .font(.subheadline.weight(.medium))
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.caption2.weight(.semibold))
                                        }
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)

                                if linkTargetToken.hasPrefix("meeting:") {
                                    TextField("New Group Name", text: $newGroupNameForStandalone)
                                        .font(.subheadline)
                                        .padding(.horizontal, 14)
                                        .padding(.bottom, 10)
                                }
                            }

                            Divider().padding(.leading, 54)

                            HStack(spacing: 12) {
                                Image(systemName: "tag.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                                    .frame(width: 28, height: 28)
                                    .background(EaseTokens.coralSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                Text("Domain")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(EaseTokens.ink)

                                Spacer()

                                Menu {
                                    ForEach(domains, id: \.self) { item in
                                        Button {
                                            domain = item
                                        } label: {
                                            if domain == item {
                                                Label(item, systemImage: "checkmark")
                                            } else {
                                                Text(item)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(domain)
                                            .font(.subheadline.weight(.medium))
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .easeCard(cornerRadius: 22)

                        if let scheduleError {
                            Text(scheduleError)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(EaseTokens.red)
                                .padding(.horizontal, 4)
                        }

                        // Primary Actions: Full-Width Stacked Start Meeting Now + Save to Schedule (Exact Meetree_IOS)
                        VStack(spacing: 10) {
                            Button {
                                createAndStart()
                            } label: {
                                Label("Start Meeting Now", systemImage: "mic.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 50)
                                    .background(EaseTokens.coralBentoGradient)
                                    .clipShape(Capsule())
                                    .shadow(color: Color(hex: 0xFF622B, alpha: 0.24), radius: 10, x: 0, y: 4)
                            }
                            .buttonStyle(.plain)

                            Button {
                                saveToAppleCalendar()
                            } label: {
                                Label(isScheduling ? "Saving to Calendar…" : "Save to Schedule", systemImage: "calendar.badge.plus")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(EaseTokens.smokedPillGradient)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isScheduling)
                        }

                        // OR Divider
                        HStack(spacing: 12) {
                            Rectangle()
                                .fill(EaseTokens.border)
                                .frame(height: 1)
                            Text("OR")
                                .font(.caption2.weight(.bold))
                                .tracking(1.2)
                                .foregroundStyle(EaseTokens.inkTertiary)
                            Rectangle()
                                .fill(EaseTokens.border)
                                .frame(height: 1)
                        }

                        // Import Audio or Files Dropdown Card
                        HStack(spacing: 12) {
                            Image(systemName: "tray.and.arrow.down.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(EaseTokens.ink)
                                .frame(width: 30, height: 30)
                                .background(EaseTokens.surfaceMuted)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            Text("Import Audio or Files")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(EaseTokens.ink)

                            Spacer()

                            Menu {
                                Button {
                                    dismiss()
                                    onPickAudioImport?()
                                } label: {
                                    Label("Audio File (.m4a, .mp3, .wav)", systemImage: "waveform")
                                }

                                Button {
                                    dismiss()
                                    onPickAudioImport?()
                                } label: {
                                    Label("Apple Voice Memos", systemImage: "mic.square")
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Choose")
                                        .font(.subheadline.weight(.medium))
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(EaseTokens.inkSecondary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .easeCard(cornerRadius: 22)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Plan a Meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
            }
            .sheet(isPresented: $showParticipantsSheet) {
                participantsPickerSheet
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var participantsPickerSheet: some View {
        NavigationStack {
            Form {
                if !participants.isEmpty {
                    Section("Added (\(participants.count))") {
                        ForEach(participants) { p in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.alias.isEmpty ? p.name : "\(p.name) (\(p.alias))")
                                    .font(.body.weight(.medium))
                                if !p.phone.isEmpty || !p.email.isEmpty {
                                    Text([p.phone, p.email].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { participants.remove(atOffsets: $0) }
                    }
                }

                Section("Add Participant") {
                    TextField("Name", text: $pName)
                    TextField("Alias / Nickname (optional)", text: $pAlias)
                    TextField("Phone (optional)", text: $pPhone).keyboardType(.phonePad)
                    TextField("Email (optional)", text: $pEmail).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    Button("Add Participant") {
                        let clean = pName.trimmingCharacters(in: .whitespaces)
                        guard !clean.isEmpty else { return }
                        participants.append(ParticipantContact(name: clean, phone: pPhone, email: pEmail, alias: pAlias))
                        pName = ""; pPhone = ""; pEmail = ""; pAlias = ""
                    }
                    .disabled(pName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Participants")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showParticipantsSheet = false }
                }
            }
        }
    }

    private func createAndStart() {
        EaseHaptics.done()
        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalAgenda = agenda.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalVenue = venue.trimmingCharacters(in: .whitespacesAndNewlines)

        let meeting = Meeting(
            title: finalTitle.isEmpty ? "Meeting \(Date().formatted(date: .omitted, time: .shortened))" : finalTitle,
            domain: domain,
            agenda: finalAgenda,
            venue: finalVenue,
            processingStatus: "recording",
            transcriptionEngineUsed: AppSettings.debugTranscriptionEngine.rawValue,
            speakerLabellingEnabled: AppSettings.speakerLabellingEnabled,
            participants: participants
        )

        if !linkTargetToken.isEmpty {
            if linkTargetToken.hasPrefix("group:") {
                let gid = String(linkTargetToken.dropFirst("group:".count))
                if let group = groups.first(where: { $0.id == gid }) {
                    meeting.group = group
                }
            } else if linkTargetToken.hasPrefix("meeting:") {
                let mid = String(linkTargetToken.dropFirst("meeting:".count))
                if let prior = standaloneMeetings.first(where: { $0.id == mid }) {
                    modelContext.insert(meeting)
                    let groupName = newGroupNameForStandalone.trimmingCharacters(in: .whitespacesAndNewlines)
                    _ = MemoryCoordinator.linkMeetingsIntoNewGroup(
                        first: prior,
                        second: meeting,
                        groupName: groupName.isEmpty ? prior.title : groupName,
                        context: modelContext
                    )
                    dismiss()
                    onStartRecording(meeting)
                    return
                }
            }
        }

        modelContext.insert(meeting)
        try? modelContext.save()
        dismiss()
        onStartRecording(meeting)
    }

    private func saveToAppleCalendar() {
        isScheduling = true
        scheduleError = nil
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? "Scheduled Meeting" : cleanTitle
        let groupId: String? = linkTargetToken.hasPrefix("group:")
            ? String(linkTargetToken.dropFirst("group:".count))
            : nil

        Task {
            do {
                _ = try await EventKitService.shared.createScheduledMeeting(
                    title: finalTitle,
                    startDate: scheduleDate,
                    durationMinutes: 45,
                    participants: participants,
                    groupId: groupId,
                    standaloneMeetingId: nil,
                    reminderMinutesBefore: 15,
                    agenda: agenda,
                    venue: venue
                )
                EaseHaptics.done()
                isScheduling = false
                dismiss()
            } catch {
                scheduleError = error.localizedDescription
                isScheduling = false
            }
        }
    }
}

#if DEBUG
#Preview("New Meeting Sheet") {
    NewMeetingSheet { _ in }
        .modelContainer(EasePreviewData.container)
}
#endif

import EventKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct DeskView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var path: NavigationPath

    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    @Query(sort: \ActionItemRecord.createdAt, order: .reverse) private var actionItems: [ActionItemRecord]
    @Query(sort: \MeetingGroup.updatedAt, order: .reverse) private var groups: [MeetingGroup]

    @StateObject private var ek = EventKitService.shared
    @StateObject private var recorder = AudioRecorderService.shared

    @State private var showNewMeetingSheet = false
    @State private var showAudioImporter = false
    @State private var recoveredFiles: [RecoveredAudioRecording] = []

    // Floating Ask Bar State
    @State private var askText = ""
    @State private var isAskBarCollapsed = false

    // Rename & Delete State
    @State private var renameTarget: Meeting?
    @State private var renameText = ""
    @State private var deleteTarget: Meeting?
    @State private var toastMessage: String?
    @State private var showCalendarSettingsAlert = false

    // UI State
    @State private var ringBreathing = false
    @State private var taskSegment: TaskSegment = .assignedToMe

    private enum TaskSegment: String, CaseIterable {
        case assignedToMe = "Assigned to me"
        case assignedByMe = "Assigned by me"
    }

    var onStartRecordingFromEvent: ((_ title: String, _ participants: [ParticipantContact], _ group: MeetingGroup?, _ eventId: String?) -> Void)
    var onStartQuickRecording: (() -> Void)
    var onStartCreatedMeeting: ((Meeting) -> Void)

    private var needsReviewMeetings: [Meeting] {
        meetings.filter {
            ($0.processingStatus == "completed" && !$0.isReviewed) ||
            ["queued", "transcribing", "extracting", "failed"].contains($0.processingStatus)
        }
    }

    private var openActionItems: [ActionItemRecord] {
        actionItems.filter(\.isOpen)
    }

    private var totalTasksCount: Int {
        actionItems.filter { $0.status != "not_relevant" }.count
    }

    private var completedTasksCount: Int {
        actionItems.filter { $0.status == "done" }.count
    }

    private var completionProgress: Double {
        guard totalTasksCount > 0 else { return 0 }
        return Double(completedTasksCount) / Double(totalTasksCount)
    }

    private var currentOwnerName: String {
        AppSettings.currentOwnerDisplayName
    }

    private var assignedToMeItems: [ActionItemRecord] {
        actionItems.filter { item in
            item.status != "not_relevant" &&
            (item.owner == currentOwnerName || item.owner == "Me")
        }
    }

    private var assignedByMeItems: [ActionItemRecord] {
        actionItems.filter { item in
            item.status != "not_relevant" &&
            item.owner != currentOwnerName &&
            item.owner != "Me"
        }
    }

    private var latestConnections: [(meeting: Meeting, connection: ConnectionDTO)] {
        meetings
            .filter { $0.processingStatus == "completed" && !$0.connections.isEmpty }
            .flatMap { m in m.connections.map { (m, $0) } }
    }

    private var avatarInitials: String {
        let name = AppSettings.userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "ME" }
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "ME" : String(letters).uppercased()
    }

    private var isFirstUserEmptyHome: Bool {
        meetings.isEmpty && ek.upcomingEvents.isEmpty && recoveredFiles.isEmpty
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                AmbientCanvas()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Inline Top Header ("Mee" + baseline-aligned Tree Icon + Profile Avatar)
                        HStack(alignment: .center) {
                            HStack(alignment: .lastTextBaseline, spacing: 1) {
                                Text("Mee")
                                    .font(.system(size: 34, weight: .heavy))
                                    .tracking(-1.3)
                                    .foregroundStyle(EaseTokens.ink)

                                Image("MeetreeTreeIcon")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 42)
                                    .alignmentGuide(.lastTextBaseline) { d in
                                        d[.bottom] - 1
                                    }
                            }
                            .accessibilityLabel("Meetree")

                            Spacer()

                            Button {
                                EaseHaptics.tap()
                                path.append(EaseRoute.profile)
                            } label: {
                                Text(avatarInitials)
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(EaseTokens.ink)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                                    .shadow(color: Color(hex: 0x111111, alpha: 0.08), radius: 6, x: 0, y: 2)
                            }
                            .accessibilityLabel("Profile and settings")
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 8)
                        .padding(.bottom, 16)

                        // 2-Pill Quick Action Bar (Schedule & Meetings)
                        GlassEffectContainer(spacing: 10) {
                            HStack(spacing: 10) {
                                Button {
                                    EaseHaptics.tap()
                                    path.append(EaseRoute.calendar)
                                } label: {
                                    Label("Schedule", systemImage: "calendar")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(EaseTokens.ink)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .glassEffect(.regular.interactive(), in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    EaseHaptics.tap()
                                    path.append(EaseRoute.meetings)
                                } label: {
                                    Label("Meetings", systemImage: "rectangle.stack.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(EaseTokens.ink)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .glassEffect(.regular.interactive(), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.bottom, 12)

                        // 2-Column Bento Hero Grid
                        HStack(alignment: .top, spacing: 8) {
                            Button {
                                EaseHaptics.tap()
                                showNewMeetingSheet = true
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    Circle()
                                        .stroke(Color.white.opacity(0.14), lineWidth: 18)
                                        .frame(width: 112, height: 112)
                                        .scaleEffect(ringBreathing ? 1.05 : 0.96)
                                        .offset(x: 34, y: -34)

                                    VStack(alignment: .leading) {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 28, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.92))

                                        Spacer()

                                        Text("Plan a\nmeeting")
                                            .font(.title3.weight(.heavy))
                                            .tracking(-0.5)
                                            .lineSpacing(1)
                                            .foregroundStyle(.white)

                                        Text("Record, schedule or import")
                                            .font(.caption)
                                            .foregroundStyle(Color.white.opacity(0.86))
                                            .padding(.top, 2)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 16)
                                    .frame(maxWidth: .infinity, minHeight: 192, alignment: .leading)
                                }
                                .background(EaseTokens.coralBentoGradient)
                                .clipShape(RoundedRectangle(cornerRadius: EaseTokens.radiusBento, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: EaseTokens.radiusBento, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.34), lineWidth: 0.8)
                                )
                                .shadow(color: Color(hex: 0xFF622B, alpha: 0.24), radius: 12, x: 0, y: 6)
                            }
                            .buttonStyle(.plain)

                            VStack(spacing: 8) {
                                Button {
                                    EaseHaptics.tap()
                                    path.append(EaseRoute.allActionItems)
                                } label: {
                                    VStack(alignment: .leading) {
                                        HStack {
                                            Text("\(openActionItems.count) open")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(EaseTokens.ink)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(Color(hex: 0x111111, alpha: 0.08))
                                                .clipShape(Capsule())

                                            Spacer()

                                            ZStack {
                                                Circle()
                                                    .fill(Color.white.opacity(0.84))
                                                Circle()
                                                    .stroke(Color(hex: 0x111111, alpha: 0.08), lineWidth: 2.5)
                                                Circle()
                                                    .trim(from: 0, to: max(0.06, completionProgress))
                                                    .stroke(EaseTokens.lilacDeep, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                                    .rotationEffect(.degrees(-90))
                                                Image(systemName: "checklist")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundStyle(EaseTokens.lilacDeep)
                                            }
                                            .frame(width: 28, height: 28)
                                            .animation(EaseTokens.springAnimation, value: completionProgress)
                                        }

                                        Spacer()

                                        Text("Action items")
                                            .font(.headline.weight(.heavy))
                                            .tracking(-0.4)
                                            .foregroundStyle(EaseTokens.ink)

                                        Text("Review & manage")
                                            .font(.caption)
                                            .foregroundStyle(Color(hex: 0x4B4453))
                                            .padding(.top, 1)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 14)
                                    .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
                                    .background(EaseTokens.lilacGradient)
                                    .clipShape(RoundedRectangle(cornerRadius: EaseTokens.radiusBento, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: EaseTokens.radiusBento, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.70), lineWidth: 0.8)
                                    )
                                    .shadow(color: Color(hex: 0x9A55CF, alpha: 0.12), radius: 10, x: 0, y: 5)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    EaseHaptics.medium()
                                    onStartQuickRecording()
                                } label: {
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(Color(hex: 0xFF5733))
                                            .frame(width: 8, height: 8)
                                            .shadow(color: Color(hex: 0xFF5733, alpha: 0.55), radius: 4)
                                            .scaleEffect(ringBreathing ? 1.15 : 0.92)

                                        Text("Record")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)

                                        Image(systemName: "mic.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.white.opacity(0.72))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 54)
                                    .background(EaseTokens.smokedPillGradient)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.5))
                                    .shadow(color: Color(hex: 0x111111, alpha: 0.18), radius: 10, x: 0, y: 6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.bottom, 18)

                        if let toastMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(EaseTokens.green)
                                Text(toastMessage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(EaseTokens.ink)
                                Spacer()
                            }
                            .padding(12)
                            .easeCard(cornerRadius: 16)
                            .padding(.bottom, 14)
                        }

                        // Recovered Partial Audio
                        if !recoveredFiles.isEmpty {
                            SectionHeaderRow(title: "RECOVERED AUDIO", trailingText: "\(recoveredFiles.count)")
                            VStack(spacing: 10) {
                                ForEach(recoveredFiles) { item in
                                    HStack(spacing: 12) {
                                        Image(systemName: "waveform.badge.exclamationmark")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(EaseTokens.coralDeep)
                                            .frame(width: 36, height: 36)
                                            .background(EaseTokens.coralSoft)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Interrupted Recording")
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(EaseTokens.ink)
                                            Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                                .font(.caption)
                                                .foregroundStyle(EaseTokens.inkSecondary)
                                        }
                                        Spacer()
                                        Button("Process") { processRecovered(item) }
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(EaseTokens.coralDeep)
                                            .clipShape(Capsule())
                                        Button {
                                            try? FileManager.default.removeItem(at: item.fileURL)
                                            refreshRecovered()
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(EaseTokens.red)
                                        }
                                    }
                                    .padding(14)
                                    .easeCard()
                                }
                            }
                            .padding(.bottom, 18)
                        }

                        // FIRST-USER WELCOME HERO CARD (Screenshot 4) vs Live Briefing Content
                        if isFirstUserEmptyHome {
                            FirstUserWelcomeCard {
                                EaseHaptics.medium()
                                onStartQuickRecording()
                            }
                            .padding(.bottom, 16)

                            if !ek.hasCalendarAccess {
                                calendarConnectCard
                                    .padding(.bottom, 16)
                            }
                        } else {
                            // Up Next (Synced with Apple Calendar)
                            if !ek.hasCalendarAccess {
                                calendarConnectCard
                                    .padding(.bottom, 18)
                            } else if let nextEvent = ek.upcomingEvents.first {
                                let meta = ek.metadata(for: nextEvent.eventIdentifier)
                                let linkedGroup = meta?.groupId.flatMap { gid in groups.first(where: { $0.id == gid }) }
                                let todayCount = ek.upcomingEvents.filter { Calendar.current.isDateInToday($0.startDate) }.count

                                SectionHeaderRow(
                                    title: "Up next",
                                    trailingText: todayCount > 0 ? "\(todayCount) today" : "\(ek.upcomingEvents.count) upcoming",
                                    trailingColor: EaseTokens.coral
                                )

                                UpNextCardView(
                                    event: nextEvent,
                                    linkedGroupName: linkedGroup?.name,
                                    participants: meta?.participants ?? [],
                                    onReminder: { addReminder(for: nextEvent) },
                                    onStart: {
                                        onStartRecordingFromEvent(
                                            nextEvent.title ?? "Meeting",
                                            meta?.participants ?? [],
                                            linkedGroup,
                                            nextEvent.eventIdentifier
                                        )
                                    }
                                )
                                .padding(.bottom, 20)
                            }

                            // Needs Review / Processing
                            if !needsReviewMeetings.isEmpty {
                                SectionHeaderRow(title: "Needs review", trailingText: "\(needsReviewMeetings.count)", trailingColor: EaseTokens.coralDeep)

                                VStack(spacing: 10) {
                                    ForEach(needsReviewMeetings) { meeting in
                                        Button {
                                            let route: EaseRoute = meeting.processingStatus == "completed"
                                                ? .meetingMoM(meeting)
                                                : .processing(meeting)
                                            path.append(route)
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: meeting.processingStatus == "failed" ? "exclamationmark.triangle.fill" : "doc.text.fill")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(meeting.processingStatus == "failed" ? EaseTokens.red : EaseTokens.coralDeep)
                                                    .frame(width: 36, height: 36)
                                                    .background(meeting.processingStatus == "failed" ? EaseTokens.redSoft : EaseTokens.coralSoft)
                                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(displayTitle(for: meeting))
                                                        .font(.subheadline.weight(.bold))
                                                        .foregroundStyle(EaseTokens.ink)
                                                        .lineLimit(2)
                                                    Text(statusSubtitle(for: meeting))
                                                        .font(.caption)
                                                        .foregroundStyle(meeting.processingStatus == "failed" ? EaseTokens.red : EaseTokens.inkSecondary)
                                                }
                                                Spacer()
                                                if meeting.processingStatus == "completed" {
                                                    EaseChip(text: "Review", style: .coral)
                                                } else if meeting.processingStatus != "failed" {
                                                    ProgressView()
                                                }
                                            }
                                            .padding(14)
                                            .easeCard()
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button {
                                                renameText = meeting.title
                                                renameTarget = meeting
                                            } label: {
                                                Label("Rename", systemImage: "pencil")
                                            }
                                            Button(role: .destructive) {
                                                deleteTarget = meeting
                                            } label: {
                                                Label("Delete", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                                .padding(.bottom, 20)
                            }

                            // Important Tasks (Matches Meetree_IOS Image 4 with ActionItemCardView)
                            let rawBucket = taskSegment == .assignedToMe ? assignedToMeItems : assignedByMeItems
                            let importantOpen = rawBucket.filter { $0.isOpen && $0.important }
                            let itemsToShow = importantOpen.isEmpty ? rawBucket.filter(\.isOpen) : importantOpen
                            let openCount = rawBucket.filter(\.isOpen).count

                            SectionHeaderRow(
                                title: "Important tasks",
                                trailingText: openCount > 0 ? "\(openCount) open" : nil,
                                trailingColor: EaseTokens.coralDeep
                            )

                            Picker("Task Assignment", selection: $taskSegment.animation(EaseTokens.springAnimation)) {
                                ForEach(TaskSegment.allCases, id: \.self) { seg in
                                    Text(seg.rawValue).tag(seg)
                                }
                            }
                            .pickerStyle(.segmented)
                            .padding(.bottom, 10)

                            if itemsToShow.isEmpty {
                                HStack(spacing: 12) {
                                    MeetreeMascotView(pose: .empty, size: 44, style: .float)
                                    Text(taskSegment == .assignedToMe ? "No important tasks pending for you." : "No important delegated tasks pending.")
                                        .font(.subheadline)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                    Spacer()
                                }
                                .padding(14)
                                .easeCard()
                                .padding(.bottom, 20)
                            } else {
                                VStack(spacing: 10) {
                                    ForEach(itemsToShow.prefix(2)) { item in
                                        ActionItemCardView(
                                            item: item,
                                            meetingTitle: item.meeting.map { displayTitle(for: $0) } ?? "Meeting",
                                            isAssignedToMe: taskSegment == .assignedToMe,
                                            onToggleDone: {
                                                EaseHaptics.done()
                                                withAnimation(EaseTokens.springAnimation) {
                                                    item.status = item.status == "done" ? "open" : "done"
                                                }
                                                try? modelContext.save()
                                            },
                                            onNudge: {
                                                EaseHaptics.tap()
                                                toastMessage = "Nudged \(item.owner)"
                                            },
                                            onViewDetails: {
                                                if let mid = item.meeting?.id {
                                                    path.append(EaseRoute.taskDetail(meetingId: mid, actionId: item.id))
                                                }
                                            }
                                        )
                                    }
                                }
                                .padding(.bottom, 20)
                            }

                            // What Changed (Matches Images 2 & 9: Clean white card + 42x42 solid icon badge)
                            if !latestConnections.isEmpty {
                                SectionHeaderRow(title: "What changed", showsChevron: true) {
                                    path.append(EaseRoute.meetings)
                                }

                                VStack(spacing: 10) {
                                    ForEach(latestConnections.prefix(4), id: \.connection.id) { pair in
                                        let isRevised = pair.connection.type == "CONTRADICTS"
                                        let badgeBg: Color = isRevised ? EaseTokens.lilacDeep : EaseTokens.coral
                                        let tagText: String = {
                                            switch pair.connection.type {
                                            case "CONTRADICTS": return "TERMS REVISED"
                                            case "UPDATES": return "FLOW UPDATED"
                                            default: return "CONFIRMED"
                                            }
                                        }()
                                        let badgeIcon = isRevised ? "chart.line.uptrend.xyaxis" : "arrow.triangle.2.circlepath"

                                        Button {
                                            path.append(EaseRoute.meetingMoM(pair.meeting))
                                        } label: {
                                            VStack(alignment: .leading, spacing: 10) {
                                                HStack(alignment: .center, spacing: 12) {
                                                    Image(systemName: badgeIcon)
                                                        .font(.system(size: 18, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .frame(width: 42, height: 42)
                                                        .background(badgeBg)
                                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(tagText)
                                                            .font(.system(size: 10.5, weight: .bold))
                                                            .tracking(0.6)
                                                            .foregroundStyle(badgeBg)

                                                        Text(displayTitle(for: pair.meeting))
                                                            .font(.subheadline.weight(.bold))
                                                            .foregroundStyle(EaseTokens.ink)
                                                            .lineLimit(1)
                                                    }

                                                    Spacer(minLength: 6)

                                                    Text(pair.meeting.createdAt.formatted(date: .abbreviated, time: .omitted))
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(EaseTokens.inkSecondary)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(EaseTokens.surfaceMuted)
                                                        .clipShape(Capsule())
                                                }

                                                Text(pair.connection.note)
                                                    .font(.subheadline)
                                                    .foregroundStyle(EaseTokens.ink)
                                                    .multilineTextAlignment(.leading)
                                                    .lineSpacing(2)
                                                    .lineLimit(2)
                                            }
                                            .padding(16)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .easeCard(cornerRadius: EaseTokens.radiusCard)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 108)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top
                } action: { _, offset in
                    if offset > 40 && !isAskBarCollapsed {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                            isAskBarCollapsed = true
                        }
                    } else if offset < 16 && isAskBarCollapsed {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                            isAskBarCollapsed = false
                        }
                    }
                }

                // Floating Collapsible Meetree Ask Bar
                AskBarView(
                    text: $askText,
                    isCollapsed: isAskBarCollapsed,
                    onExpand: {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                            isAskBarCollapsed = false
                        }
                    },
                    onSend: { query in
                        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                        askText = ""
                        path.append(EaseRoute.chat(initialQuery: q.isEmpty ? nil : q))
                    }
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: EaseRoute.self) { route in
                switch route {
                case .meetings:
                    MeetingsView(path: $path) { created in
                        onStartCreatedMeeting(created)
                    }
                case .calendar:
                    CalendarView(
                        embeddedInStack: true,
                        onStartFromEvent: { title, participants, group, eventId in
                            onStartRecordingFromEvent(title, participants, group, eventId)
                        },
                        onOpenMoM: { meeting in
                            path.append(EaseRoute.meetingMoM(meeting))
                        }
                    )
                case .profile:
                    ProfileView(
                        embeddedInStack: true,
                        onOpenWatch: { path.append(EaseRoute.watch) },
                        onOpenShortcuts: { path.append(EaseRoute.shortcuts) },
                        onOpenSettings: { path.append(EaseRoute.settings) },
                        onOpenSharedLinks: { path.append(EaseRoute.sharedLinks) }
                    )
                case .watch:
                    WatchRemoteCompanionView()
                case .shortcuts:
                    ShortcutsView()
                case .settings:
                    SettingsView()
                case .sharedLinks:
                    SharedLinksView(embeddedInStack: true)
                case .chat(let initialQuery):
                    ChatView(path: $path, initialQuery: initialQuery)
                case .allActionItems:
                    AllActionItemsView(path: $path)
                case .taskDetail(let mid, let aid):
                    TaskDetailScreen(path: $path, meetingId: mid, actionId: aid)
                case .meetingMoM(let m):
                    MeetingMoMView(meeting: m, path: $path)
                case .processing(let m):
                    ProcessingStatusView(meeting: m) { completed in
                        if !path.isEmpty { path.removeLast() }
                        path.append(EaseRoute.meetingMoM(completed))
                    }
                case .groupOverview(let g):
                    GroupOverviewView(group: g)
                case .actionItems(let m):
                    ActionItemsView(meeting: m, path: $path)
                }
            }
            .sheet(isPresented: $showNewMeetingSheet) {
                NewMeetingSheet(
                    onStartRecording: { created in
                        onStartCreatedMeeting(created)
                    },
                    onPickAudioImport: {
                        showAudioImporter = true
                    }
                )
            }
            .fileImporter(
                isPresented: $showAudioImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: false
            ) { result in
                handleImportedAudio(result)
            }
            .alert("Enable Calendar Access", isPresented: $showCalendarSettingsAlert) {
                Button("Open Settings") { ek.openSystemSettings() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Calendar access was previously denied. Enable Calendar permissions in iOS Settings to sync upcoming meetings.")
            }
            .alert("Rename Meeting", isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("Meeting Title", text: $renameText)
                Button("Save") {
                    if let target = renameTarget {
                        MeetingStoreActions.renameMeeting(target, to: renameText, context: modelContext)
                    }
                    renameTarget = nil
                }
                Button("Cancel", role: .cancel) { renameTarget = nil }
            }
            .confirmationDialog(
                "Delete \"\(deleteTarget?.title ?? "Meeting")\"?",
                isPresented: Binding(
                    get: { deleteTarget != nil },
                    set: { if !$0 { deleteTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Meeting", role: .destructive) {
                    if let target = deleteTarget {
                        MeetingStoreActions.deleteMeeting(target, context: modelContext)
                    }
                    deleteTarget = nil
                }
                Button("Cancel", role: .cancel) { deleteTarget = nil }
            }
            .onAppear {
                ek.loadEvents(daysAhead: 7)
                refreshRecovered()
                BackgroundJobCoordinator.shared.resumeIncompleteJobs(modelContext: modelContext)
                withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                    ringBreathing = true
                }
            }
        }
    }

    private var calendarConnectCard: some View {
        Button {
            EaseHaptics.tap()
            Task {
                let ok = await ek.requestCalendarAccess()
                if !ok && ek.needsCalendarSettingsRedirect {
                    showCalendarSettingsAlert = true
                }
            }
        } label: {
            HStack(spacing: 12) {
                AppleCalendarLogoBadge(size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sync Apple Calendar")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(EaseTokens.ink)
                    Text(ek.needsCalendarSettingsRedirect ? "Tap to enable access in Settings" : "See upcoming meetings and set reminders.")
                        .font(.caption)
                        .foregroundStyle(EaseTokens.inkSecondary)
                }
                Spacer()
                EaseChip(text: ek.needsCalendarSettingsRedirect ? "Settings" : "Connect", style: .coral)
            }
            .padding(14)
            .easeCard()
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers
    private func handleImportedAudio(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let src = urls.first else { return }
        let accessing = src.startAccessingSecurityScopedResource()
        defer {
            if accessing { src.stopAccessingSecurityScopedResource() }
        }
        do {
            let ext = src.pathExtension.isEmpty ? "m4a" : src.pathExtension
            let destName = "import_\(UUID().uuidString.prefix(8)).\(ext)"
            let destURL = DataProtectionService.audioDirectoryURL().appendingPathComponent(destName)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: src, to: destURL)
            DataProtectionService.protectFile(destURL, excludeFromBackup: true)

            let meeting = Meeting(
                title: src.deletingPathExtension().lastPathComponent,
                localAudioFileName: destName,
                processingStatus: "queued",
                transcriptionEngineUsed: AppSettings.debugTranscriptionEngine.rawValue,
                speakerLabellingEnabled: AppSettings.speakerLabellingEnabled
            )
            modelContext.insert(meeting)
            try? modelContext.save()
            path.append(EaseRoute.processing(meeting))
            Task {
                await BackgroundJobCoordinator.shared.submitAndTrackMeeting(meeting: meeting, modelContext: modelContext)
            }
        } catch {
            toastMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func displayTitle(for meeting: Meeting) -> String {
        if meeting.title == "New Meeting" || meeting.title.hasPrefix("Meeting ") {
            return meeting.processingStatus == "completed" ? "In-Person Discussion" : "Naming from discussion…"
        }
        return meeting.title
    }

    private func connectionIcon(_ type: String) -> String {
        switch type {
        case "CONTRADICTS": return "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90"
        case "UPDATES": return "arrow.trianglehead.2.clockwise.rotate.90"
        default: return "checkmark.seal.fill"
        }
    }

    private func connectionTint(_ type: String) -> Color {
        switch type {
        case "CONTRADICTS": return EaseTokens.red
        case "UPDATES": return EaseTokens.amber
        default: return EaseTokens.green
        }
    }

    private func addReminder(for event: EKEvent) {
        Task {
            do {
                let due = event.startDate.addingTimeInterval(-15 * 60)
                try await ek.createQuickReminder(
                    title: "Prepare: \(event.title ?? "Meeting")",
                    notes: "From Meetree",
                    dueDate: due > Date() ? due : event.startDate
                )
                toastMessage = "Reminder added to Apple Reminders."
                EaseHaptics.done()
            } catch {
                toastMessage = error.localizedDescription
            }
        }
    }

    private func refreshRecovered() {
        let known = Set(meetings.compactMap(\.localAudioFileName))
        recoveredFiles = recorder.findOrphanedRecordings(knownFileNames: known)
    }

    private func processRecovered(_ item: RecoveredAudioRecording) {
        let recovered = Meeting(
            title: "New Meeting",
            localAudioFileName: item.fileName,
            processingStatus: "queued"
        )
        modelContext.insert(recovered)
        try? modelContext.save()
        refreshRecovered()
        Task {
            await BackgroundJobCoordinator.shared.submitAndTrackMeeting(
                meeting: recovered,
                modelContext: modelContext
            )
        }
    }

    private func statusSubtitle(for meeting: Meeting) -> String {
        switch meeting.processingStatus {
        case "completed": return "Ready for review"
        case "failed": return meeting.processingError ?? "Processing failed"
        default: return "Creating minutes…"
        }
    }
}

// MARK: - Screenshot 4 First-User Welcome Hero Card
private struct FirstUserWelcomeCard: View {
    let onTapRecord: () -> Void

    var body: some View {
        Button(action: onTapRecord) {
            ZStack(alignment: .trailing) {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 20)
                    .frame(width: 140, height: 140)
                    .offset(x: 34, y: 12)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hi, I’m Meetree!")
                            .font(.title3.weight(.heavy))
                            .tracking(-0.4)
                            .foregroundStyle(.white)

                        Text("Tap Record to start your first meeting. I’ll turn it into notes and tasks.")
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    MeetreeMascotView(
                        pose: .happy,
                        size: 112,
                        style: .float
                    )
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 18)
            }
            .frame(maxWidth: .infinity, minHeight: 148)
            .background(EaseTokens.plumHeroGradient)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7)
            )
            .shadow(color: Color(hex: 0x2B0C1B, alpha: 0.16), radius: 14, x: 0, y: 7)
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
#Preview("Desk") {
    DeskView(
        path: .constant(NavigationPath()),
        onStartRecordingFromEvent: { _, _, _, _ in },
        onStartQuickRecording: {},
        onStartCreatedMeeting: { _ in }
    )
    .modelContainer(EasePreviewData.container)
}
#endif

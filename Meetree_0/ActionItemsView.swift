import SwiftData
import SwiftUI

private enum TaskAssignmentTab: String, CaseIterable, Identifiable {
    case assignedToMe = "Assigned to me"
    case assignedByMe = "Assigned by me"
    var id: String { rawValue }
}

private enum TaskDueFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case overdue = "Overdue"
    case dueSoon = "Due Soon"
    case completed = "Completed"
    var id: String { rawValue }
}

// MARK: - App-Wide Action Items Screen (Screenshots 1 & 2 Empty States + Lilac Cards)
struct AllActionItemsView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var path: NavigationPath

    @Query(sort: \ActionItemRecord.createdAt, order: .reverse) private var allActionItems: [ActionItemRecord]
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    @State private var selectedTab: TaskAssignmentTab = .assignedToMe
    @State private var dueFilter: TaskDueFilter = .all
    @State private var showAddTaskSheet = false
    @State private var toastBanner: String?

    private var currentOwnerName: String {
        AppSettings.currentOwnerDisplayName
    }

    private var activeItems: [ActionItemRecord] {
        allActionItems.filter { $0.status != "not_relevant" }
    }

    private var assignedToMeAll: [ActionItemRecord] {
        activeItems.filter { $0.owner == currentOwnerName || $0.owner == "Me" }
    }

    private var assignedByMeAll: [ActionItemRecord] {
        activeItems.filter { $0.owner != currentOwnerName && $0.owner != "Me" }
    }

    private var tabItems: [ActionItemRecord] {
        let base = selectedTab == .assignedToMe ? assignedToMeAll : assignedByMeAll
        switch dueFilter {
        case .all:
            return base
        case .overdue:
            return base.filter { $0.isOpen && ($0.dueLabel?.localizedCaseInsensitiveContains("overdue") == true) }
        case .dueSoon:
            return base.filter {
                $0.isOpen && (
                    $0.dueLabel?.localizedCaseInsensitiveContains("today") == true ||
                    $0.dueLabel?.localizedCaseInsensitiveContains("tomorrow") == true
                )
            }
        case .completed:
            return base.filter { $0.status == "done" }
        }
    }

    private var completedCount: Int {
        activeItems.filter { $0.status == "done" }.count
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let toastBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(EaseTokens.green)
                            Text(toastBanner)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EaseTokens.ink)
                            Spacer()
                        }
                        .padding(12)
                        .easeCard(cornerRadius: 14)
                    }

                    // Top Segmented Switcher (Assigned to me / Assigned by me)
                    Picker("Assignment", selection: $selectedTab.animation(EaseTokens.springAnimation)) {
                        ForEach(TaskAssignmentTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    // Filter Pills (All, Overdue, Due Soon, Completed) — matches Image 8
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(TaskDueFilter.allCases) { item in
                                let active = dueFilter == item
                                Button {
                                    EaseHaptics.tap()
                                    withAnimation(EaseTokens.springAnimation) {
                                        dueFilter = item
                                    }
                                } label: {
                                    Text(item.rawValue)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(active ? .white : EaseTokens.inkSecondary)
                                        .padding(.horizontal, 16)
                                        .frame(height: 34)
                                        .background(active ? EaseTokens.lilacDeep : EaseTokens.surface)
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule()
                                                .stroke(active ? Color.clear : EaseTokens.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !activeItems.isEmpty {
                        ActionItemsGaugeCard(completedCount: completedCount, totalCount: activeItems.count)
                    }

                    if tabItems.isEmpty {
                        // Screenshots 1 & 2 Mascot Empty States
                        emptyMascotView
                    } else {
                        VStack(spacing: 12) {
                            ForEach(tabItems) { item in
                                ActionItemCardView(
                                    item: item,
                                    meetingTitle: item.meeting?.title ?? "Meeting",
                                    isAssignedToMe: selectedTab == .assignedToMe,
                                    onToggleDone: {
                                        EaseHaptics.done()
                                        withAnimation(EaseTokens.springAnimation) {
                                            item.status = item.status == "done" ? "open" : "done"
                                        }
                                        try? modelContext.save()
                                    },
                                    onNudge: {
                                        EaseHaptics.tap()
                                        toastBanner = "Nudged \(item.owner)"
                                    },
                                    onViewDetails: {
                                        if let mid = item.meeting?.id {
                                            path.append(EaseRoute.taskDetail(meetingId: mid, actionId: item.id))
                                        }
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Action Items")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddTaskSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                }
                .buttonStyle(.plain)
                .tint(EaseTokens.ink)
                .accessibilityLabel("Add task")
            }
        }
        .sheet(isPresented: $showAddTaskSheet) {
            AddActionItemSheet(
                defaultMeetingId: meetings.first?.id ?? "",
                defaultOwner: selectedTab == .assignedToMe ? currentOwnerName : "Priya Nair"
            )
            .presentationDetents([.medium, .large])
        }
    }

    private var emptyMascotView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 48)

            MeetreeMascotView(
                pose: selectedTab == .assignedToMe ? .checklist : .happy,
                size: 162,
                style: .float,
                auraColor: EaseTokens.lilac
            )

            VStack(spacing: 6) {
                Text(selectedTab == .assignedToMe ? "No tasks assigned to you" : "No tasks assigned by you")
                    .font(.title3.weight(.heavy))
                    .tracking(-0.3)
                    .foregroundStyle(EaseTokens.ink)

                Text(selectedTab == .assignedToMe ? "Tasks assigned to you will appear here." : "Tasks you assign will appear here.")
                    .font(.subheadline)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 48)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Per-Meeting Action Items View (Matches Image 8 + Plain Black '+' Direct Add)
struct ActionItemsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var meeting: Meeting
    @Binding var path: NavigationPath

    @State private var selectedTab: TaskAssignmentTab = .assignedToMe
    @State private var dueFilter: TaskDueFilter = .all
    @State private var activeSnippet: AudioSnippetItem?
    @State private var statusBanner: String?
    @State private var exportError: String?
    @State private var showAddTaskSheet = false
    @State private var showPushSheet = false
    @State private var remindersAdded = false

    var onExportReminders: (([ActionItemRecord]) async throws -> Int)?
    var onPushTracker: ((_ providerName: String) -> Void)?

    private var currentOwnerName: String {
        AppSettings.currentOwnerDisplayName
    }

    private var openItems: [ActionItemRecord] {
        meeting.actionItems.filter(\.isOpen).sorted { $0.timeMs < $1.timeMs }
    }

    private var relevantItems: [ActionItemRecord] {
        meeting.actionItems.filter { $0.status != "not_relevant" }.sorted { $0.timeMs < $1.timeMs }
    }

    private var assignedToMeAll: [ActionItemRecord] {
        relevantItems.filter { $0.owner == currentOwnerName || $0.owner == "Me" }
    }

    private var assignedByMeAll: [ActionItemRecord] {
        relevantItems.filter { $0.owner != currentOwnerName && $0.owner != "Me" }
    }

    private var filteredItems: [ActionItemRecord] {
        let base = selectedTab == .assignedToMe ? assignedToMeAll : assignedByMeAll
        switch dueFilter {
        case .all:
            return base
        case .overdue:
            return base.filter { $0.isOpen && ($0.dueLabel?.localizedCaseInsensitiveContains("overdue") == true) }
        case .dueSoon:
            return base.filter {
                $0.isOpen && (
                    $0.dueLabel?.localizedCaseInsensitiveContains("today") == true ||
                    $0.dueLabel?.localizedCaseInsensitiveContains("tomorrow") == true
                )
            }
        case .completed:
            return base.filter { $0.status == "done" }
        }
    }

    private var doneCount: Int {
        relevantItems.filter { $0.status == "done" }.count
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(EaseTokens.green)
                            Text(statusBanner)
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.ink)
                        }
                        .padding(14)
                        .easeCard()
                    }

                    if let exportError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(EaseTokens.amber)
                            Text(exportError)
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.ink)
                        }
                        .padding(14)
                        .easeCard()
                    }

                    if !relevantItems.isEmpty {
                        ActionItemsGaugeCard(completedCount: doneCount, totalCount: relevantItems.count)
                    }

                    Picker("Assignment", selection: $selectedTab.animation(EaseTokens.springAnimation)) {
                        ForEach(TaskAssignmentTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(TaskDueFilter.allCases) { item in
                                let active = dueFilter == item
                                Button {
                                    EaseHaptics.tap()
                                    withAnimation(EaseTokens.springAnimation) {
                                        dueFilter = item
                                    }
                                } label: {
                                    Text(item.rawValue)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(active ? .white : EaseTokens.inkSecondary)
                                        .padding(.horizontal, 16)
                                        .frame(height: 34)
                                        .background(active ? EaseTokens.lilacDeep : EaseTokens.surface)
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule()
                                                .stroke(active ? Color.clear : EaseTokens.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if filteredItems.isEmpty {
                        VStack(spacing: 14) {
                            Spacer(minLength: 28)
                            MeetreeMascotView(pose: .checklist, size: 140, style: .float, auraColor: EaseTokens.lilac)
                            Text(selectedTab == .assignedToMe ? "No tasks assigned to you" : "No tasks assigned by you")
                                .font(.title3.weight(.heavy))
                                .foregroundStyle(EaseTokens.ink)
                            Text("Tap + to add a task directly to this meeting.")
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .multilineTextAlignment(.center)
                            Spacer(minLength: 28)
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredItems) { item in
                                let mine = item.owner == currentOwnerName || item.owner == "Me"
                                ActionItemCardView(
                                    item: item,
                                    meetingTitle: meeting.title,
                                    isAssignedToMe: mine,
                                    onToggleDone: {
                                        EaseHaptics.done()
                                        withAnimation(EaseTokens.springAnimation) {
                                            item.status = item.status == "done" ? "open" : "done"
                                        }
                                        try? modelContext.save()
                                    },
                                    onNudge: {
                                        EaseHaptics.tap()
                                        statusBanner = "Nudged \(item.owner)"
                                    },
                                    onViewDetails: {
                                        path.append(EaseRoute.taskDetail(meetingId: meeting.id, actionId: item.id))
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button {
                        EaseHaptics.tap()
                        showPushSheet = true
                    } label: {
                        Label("Push Tasks", systemImage: "paperplane.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(EaseTokens.ink)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        exportToReminders()
                    } label: {
                        Label(
                            remindersAdded ? "Added" : "Add Reminders",
                            systemImage: remindersAdded ? "checkmark.circle.fill" : "bell.badge.fill"
                        )
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(remindersAdded ? EaseTokens.green : EaseTokens.ink)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(openItems.isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background(
                    LinearGradient(
                        colors: [EaseTokens.bg.opacity(0.0), EaseTokens.bg.opacity(0.95), EaseTokens.bg],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .navigationTitle(meeting.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddTaskSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                }
                .buttonStyle(.plain)
                .tint(EaseTokens.ink)
                .accessibilityLabel("Add action item")
            }
        }
        .sheet(item: $activeSnippet) { snippet in
            AudioSnippetSheetView(snippet: snippet)
        }
        .sheet(isPresented: $showAddTaskSheet) {
            AddActionItemSheet(
                defaultMeetingId: meeting.id,
                defaultOwner: selectedTab == .assignedToMe ? currentOwnerName : (meeting.participants.first?.name ?? currentOwnerName),
                lockedMeeting: meeting
            )
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Push Tasks", isPresented: $showPushSheet, titleVisibility: .visible) {
            Button(AsanaTrackerService.shared.isConfigured ? "Push to Asana" : "Connect Asana (Not Configured)") {
                onPushTracker?("Asana")
            }
            .disabled(!AsanaTrackerService.shared.isConfigured)

            Button(JiraTrackerService.shared.isConfigured ? "Push to Jira" : "Connect Jira (Not Configured)") {
                onPushTracker?("Jira")
            }
            .disabled(!JiraTrackerService.shared.isConfigured)

            Button("Cancel", role: .cancel) {}
        }
    }

    private func exportToReminders() {
        exportError = nil
        statusBanner = nil
        Task {
            do {
                let count: Int
                if let handler = onExportReminders {
                    count = try await handler(openItems)
                } else {
                    count = try await EventKitService.shared.exportActionItemsToReminders(
                        items: openItems,
                        meetingTitle: meeting.title
                    )
                }
                withAnimation(EaseTokens.springAnimation) {
                    remindersAdded = true
                }
                statusBanner = "Exported \(count) action item(s) to Apple Reminders."
                EaseHaptics.done()
            } catch {
                exportError = error.localizedDescription
            }
        }
    }
}

// MARK: - Progress Gauge Card (Matches Image 8 Centered 132pt Ring)
struct ActionItemsGaugeCard: View {
    let completedCount: Int
    let totalCount: Int

    private var progress: Double {
        guard totalCount > 0 else { return 0 }
        return Double(completedCount) / Double(totalCount)
    }

    var body: some View {
        VStack {
            ZStack {
                Circle()
                    .stroke(Color(hex: 0xEDE8F4), lineWidth: 14)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        LinearGradient(
                            colors: [EaseTokens.coral, Color(hex: 0xB854B5)],
                            startPoint: .topTrailing,
                            endPoint: .bottom
                        ),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(EaseTokens.springAnimation, value: progress)

                VStack(spacing: 2) {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.title.weight(.heavy).monospacedDigit())
                        .foregroundStyle(EaseTokens.ink)
                    Text("\(completedCount) of \(totalCount) done")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(EaseTokens.inkSecondary)
                }
            }
            .frame(width: 132, height: 132)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .easeCard(cornerRadius: 22)
    }
}

// MARK: - Light Lilac Action Item Card (Matches Action Items Bento Card)
struct ActionItemCardView: View {
    let item: ActionItemRecord
    let meetingTitle: String
    let isAssignedToMe: Bool
    let onToggleDone: () -> Void
    let onNudge: () -> Void
    let onViewDetails: () -> Void

    private var isDone: Bool {
        item.status == "done"
    }

    private var isOverdue: Bool {
        !isDone && item.dueLabel?.localizedCaseInsensitiveContains("overdue") == true
    }

    private var personName: String {
        isAssignedToMe ? item.assignedBy : item.owner
    }

    private var shortOwnerText: String {
        let prefix = isAssignedToMe ? "From" : "To"
        return "\(prefix) \(personName)"
    }

    private var personInitials: String {
        personName.split(separator: " ")
            .prefix(2)
            .compactMap { $0.first.map(String.init) }
            .joined()
            .uppercased()
    }

    private var statusBadgeBackground: Color {
        switch item.displayStatus {
        case .pending: return Color.white.opacity(0.68)
        case .inProgress: return EaseTokens.amberSoft
        case .completed: return EaseTokens.greenSoft
        }
    }

    private var statusBadgeTextColor: Color {
        switch item.displayStatus {
        case .pending: return Color(hex: 0x4B4453)
        case .inProgress: return EaseTokens.amber
        case .completed: return EaseTokens.green
        }
    }

    private var statusIconName: String {
        switch item.displayStatus {
        case .pending: return "circle"
        case .inProgress: return "clock.arrow.circlepath"
        case .completed: return "checkmark.circle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                if !isAssignedToMe {
                    Label(item.displayStatus.rawValue, systemImage: statusIconName)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(statusBadgeTextColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(statusBadgeBackground)
                        .clipShape(Capsule())
                } else if isDone {
                    Label("Completed", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(EaseTokens.green)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(EaseTokens.greenSoft)
                        .clipShape(Capsule())
                } else if item.status == "in_progress" {
                    Label("In Progress", systemImage: "clock.arrow.circlepath")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(EaseTokens.amber)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(EaseTokens.amberSoft)
                        .clipShape(Capsule())
                }

                if let due = item.dueLabel, !due.isEmpty, !isDone {
                    Label(due, systemImage: isOverdue ? "exclamationmark.circle.fill" : "calendar")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isOverdue ? Color.white : Color(hex: 0x3D2C4D))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(isOverdue ? EaseTokens.red : Color.white.opacity(0.76))
                        .clipShape(Capsule())
                }

                if isAssignedToMe && item.important && !isDone {
                    Label("Important", systemImage: "flame.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(EaseTokens.coralDeep)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(EaseTokens.coralSoft)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(hex: 0x5B4B6B))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.text)
                    .font(.headline.weight(.bold))
                    .tracking(-0.2)
                    .foregroundStyle(isDone ? Color(hex: 0x5B4B6B) : EaseTokens.ink)
                    .strikethrough(isDone)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 5) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11, weight: .semibold))
                    Text(meetingTitle)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color(hex: 0x5B4B6B))
            }

            Rectangle()
                .fill(Color(hex: 0x111111, alpha: 0.08))
                .frame(height: 0.75)

            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 7) {
                    Text(personInitials.isEmpty ? "ME" : personInitials)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(EaseTokens.ink)
                        .clipShape(Circle())

                    Text(shortOwnerText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x3A2F47))
                        .lineLimit(1)

                    if !item.comments.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "bubble.left")
                                .font(.system(size: 10, weight: .semibold))
                            Text("\(item.comments.count)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                        }
                        .foregroundStyle(Color(hex: 0x5B4B6B))
                        .padding(.leading, 4)
                    }
                }

                Spacer(minLength: 8)

                if isAssignedToMe {
                    Button(action: onToggleDone) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(isDone ? Color.white.opacity(0.28) : EaseTokens.green)
                                .clipShape(Circle())

                            Text(isDone ? "Done" : "Mark Done")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isDone ? .white : EaseTokens.ink)
                        }
                        .padding(.leading, 7)
                        .padding(.trailing, 12)
                        .frame(height: 32)
                        .background(isDone ? EaseTokens.green : Color.white)
                        .clipShape(Capsule())
                        .shadow(color: Color(hex: 0x9A55CF, alpha: 0.14), radius: 5, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                } else if !isDone {
                    Button(action: onNudge) {
                        HStack(spacing: 5) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(EaseTokens.lilacDeep)
                            Text("Nudge")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EaseTokens.ink)
                        }
                        .padding(.horizontal, 13)
                        .frame(height: 32)
                        .background(Color.white)
                        .clipShape(Capsule())
                        .shadow(color: Color(hex: 0x9A55CF, alpha: 0.14), radius: 5, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                EaseTokens.lilacGradient

                Circle()
                    .stroke(Color.white.opacity(0.32), lineWidth: 16)
                    .frame(width: 96, height: 96)
                    .offset(x: 28, y: -28)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.70), lineWidth: 0.8)
        )
        .shadow(color: Color(hex: 0x9A55CF, alpha: 0.12), radius: 10, x: 0, y: 5)
        .contentShape(Rectangle())
        .onTapGesture(perform: onViewDetails)
    }
}

// MARK: - Task Detail Screen (Clean Native Properties + Apple Calendar Logo + Existing Meeting Card)
struct TaskDetailScreen: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Binding var path: NavigationPath

    @Query private var meetings: [Meeting]

    let meetingId: String
    let actionId: String

    @State private var isEditingTitle = false
    @State private var draftTitle = ""
    @State private var newComment = ""
    @State private var showDeleteConfirm = false
    @State private var remindedLocally = false
    @State private var activeSnippet: AudioSnippetItem?
    @State private var toastMsg: String?

    private let dueOptions = ["None", "Due today", "Due tomorrow", "Due this week", "Overdue"]

    private var meeting: Meeting? {
        meetings.first(where: { $0.id == meetingId })
    }

    private var item: ActionItemRecord? {
        meeting?.actionItems.first(where: { $0.id == actionId })
    }

    private var currentOwnerName: String {
        AppSettings.currentOwnerDisplayName
    }

    private var availableOwners: [String] {
        var names = [currentOwnerName, "Priya Nair", "Rohan Verma", "Kabir Malhotra", "Neha Joshi"]
        if let m = meeting {
            for p in m.participants where !names.contains(p.name) {
                names.append(p.name)
            }
        }
        return Array(NSOrderedSet(array: names)) as? [String] ?? names
    }

    private func isAssignedToMe(_ current: ActionItemRecord) -> Bool {
        current.owner == currentOwnerName || current.owner == "Me"
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            if let m = meeting, let current = item {
                let assignedToMe = isAssignedToMe(current)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        if let toastMsg {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(EaseTokens.green)
                                Text(toastMsg)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(EaseTokens.ink)
                                Spacer()
                            }
                            .padding(12)
                            .easeCard(cornerRadius: 14)
                        }

                        // Clean Editorial Title
                        VStack(alignment: .leading, spacing: 6) {
                            if isEditingTitle && !assignedToMe {
                                VStack(alignment: .leading, spacing: 10) {
                                    TextField("Task title", text: $draftTitle, axis: .vertical)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(EaseTokens.ink)
                                        .padding(14)
                                        .background(EaseTokens.surface)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(EaseTokens.border, lineWidth: 0.8))

                                    HStack(spacing: 10) {
                                        Button("Cancel") {
                                            withAnimation(EaseTokens.springAnimation) { isEditingTitle = false }
                                        }
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(EaseTokens.surfaceMuted)
                                        .clipShape(Capsule())

                                        Button("Save") {
                                            let clean = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                            if !clean.isEmpty {
                                                current.text = clean
                                                try? modelContext.save()
                                            }
                                            withAnimation(EaseTokens.springAnimation) { isEditingTitle = false }
                                        }
                                        .font(.footnote.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 8)
                                        .background(EaseTokens.ink)
                                        .clipShape(Capsule())
                                    }
                                }
                            } else {
                                Text(current.text)
                                    .font(.title2.weight(.bold))
                                    .tracking(-0.35)
                                    .foregroundStyle(current.status == "done" ? EaseTokens.inkSecondary : EaseTokens.ink)
                                    .strikethrough(current.status == "done")
                                    .fixedSize(horizontal: false, vertical: true)

                                HStack(spacing: 6) {
                                    Text(assignedToMe ? "Assigned to you by \(current.assignedBy)" : "Assigned by you to \(current.owner)")
                                        .font(.subheadline)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .lineLimit(1)

                                    if assignedToMe && current.important {
                                        Text("·")
                                            .font(.subheadline)
                                            .foregroundStyle(EaseTokens.inkTertiary)
                                        Text("Important")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EaseTokens.coralDeep)
                                    }
                                }
                            }
                        }

                        // Native iOS Grouped Properties Table
                        VStack(spacing: 0) {
                            // 1. Status Row
                            HStack(spacing: 12) {
                                Image(systemName: statusIcon(for: current.displayStatus))
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(statusColor(for: current.displayStatus))
                                    .frame(width: 26, alignment: .center)

                                Text("Status")
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.inkSecondary)

                                Spacer()

                                if assignedToMe {
                                    Menu {
                                        ForEach(ActionItemDisplayStatus.allCases) { st in
                                            Button {
                                                withAnimation(EaseTokens.springAnimation) {
                                                    current.status = statusCode(for: st)
                                                    try? modelContext.save()
                                                }
                                            } label: {
                                                if current.displayStatus == st {
                                                    Label(st.rawValue, systemImage: "checkmark")
                                                } else {
                                                    Text(st.rawValue)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(current.displayStatus.rawValue)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(statusColor(for: current.displayStatus))
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(EaseTokens.inkTertiary)
                                        }
                                    }
                                } else {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(statusColor(for: current.displayStatus))
                                            .frame(width: 7, height: 7)
                                        Text(current.displayStatus.rawValue)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(EaseTokens.ink)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            Divider().padding(.leading, 54)

                            // 2. Assigned by / Assigned to Row
                            if assignedToMe {
                                HStack(spacing: 12) {
                                    Image(systemName: "person")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .frame(width: 26, alignment: .center)

                                    Text("Assigned by")
                                        .font(.subheadline)
                                        .foregroundStyle(EaseTokens.inkSecondary)

                                    Spacer()

                                    Text(current.assignedBy)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            } else {
                                HStack(spacing: 12) {
                                    Image(systemName: "person")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .frame(width: 26, alignment: .center)

                                    Text("Assigned to")
                                        .font(.subheadline)
                                        .foregroundStyle(EaseTokens.inkSecondary)

                                    Spacer()

                                    Menu {
                                        ForEach(availableOwners, id: \.self) { owner in
                                            Button {
                                                current.owner = owner
                                                try? modelContext.save()
                                            } label: {
                                                if current.owner == owner {
                                                    Label(owner == currentOwnerName ? "Me (\(owner))" : owner, systemImage: "checkmark")
                                                } else {
                                                    Text(owner == currentOwnerName ? "Me (\(owner))" : owner)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(current.owner)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(EaseTokens.ink)
                                                .lineLimit(1)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(EaseTokens.inkTertiary)
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            }

                            Divider().padding(.leading, 54)

                            // 3. Due Date Row (Real iPhone Calendar App Logo)
                            HStack(spacing: 12) {
                                AppleCalendarLogoBadge(size: 26, dueLabel: current.dueLabel)

                                Text("Due date")
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.inkSecondary)

                                Spacer()

                                if assignedToMe {
                                    Text(current.dueLabel ?? "None")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(current.dueLabel == "Overdue" ? EaseTokens.red : EaseTokens.ink)
                                        .lineLimit(1)
                                } else {
                                    Menu {
                                        ForEach(dueOptions, id: \.self) { opt in
                                            Button {
                                                current.dueLabel = opt == "None" ? nil : opt
                                                try? modelContext.save()
                                            } label: {
                                                if (current.dueLabel ?? "None") == opt {
                                                    Label(opt, systemImage: "checkmark")
                                                } else {
                                                    Text(opt)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(current.dueLabel ?? "None")
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(current.dueLabel == "Overdue" ? EaseTokens.red : EaseTokens.ink)
                                                .lineLimit(1)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(EaseTokens.inkTertiary)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            // 4. Priority Toggle (Only when Assigned by me)
                            if !assignedToMe {
                                Divider().padding(.leading, 54)

                                Toggle(
                                    isOn: Binding(
                                        get: { current.important },
                                        set: { newVal in
                                            current.important = newVal
                                            try? modelContext.save()
                                        }
                                    )
                                ) {
                                    HStack(spacing: 12) {
                                        Image(systemName: current.important ? "flag.fill" : "flag")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(current.important ? EaseTokens.coralDeep : EaseTokens.inkSecondary)
                                            .frame(width: 26, alignment: .center)

                                        Text("Important")
                                            .font(.subheadline)
                                            .foregroundStyle(EaseTokens.inkSecondary)
                                    }
                                }
                                .tint(EaseTokens.coral)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }
                        .easeCard(cornerRadius: 16)

                        // Audio Evidence Quote (if extracted from meeting audio)
                        if !current.evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("“\(current.evidence)”")
                                    .font(.footnote)
                                    .italic()
                                    .foregroundStyle(EaseTokens.inkSecondary)

                                HStack {
                                    Text("At \(formatMs(current.timeMs))")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(EaseTokens.inkTertiary)
                                    Spacer()
                                    Button {
                                        activeSnippet = AudioSnippetItem(
                                            title: current.text,
                                            quoteText: current.evidence,
                                            speaker: "Meeting",
                                            startMs: current.timeMs,
                                            endMs: current.timeMs + 8000,
                                            audioURL: m.audioURL
                                        )
                                    } label: {
                                        Label("Play audio", systemImage: "waveform")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(EaseTokens.coralDeep)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(14)
                            .easeCard(cornerRadius: 16)
                        }

                        // Existing Meeting Card (reused directly with taskContext labels & agenda dropdown)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("From Meeting")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .padding(.horizontal, 4)

                            MeetingCardView(
                                meeting: m,
                                showAgendaChevron: true,
                                displayMode: .taskContext
                            ) {
                                path.append(EaseRoute.meetingMoM(m))
                            }
                        }

                        // Role-Scoped Action Buttons
                        if assignedToMe {
                            VStack(spacing: 10) {
                                Button {
                                    Task {
                                        do {
                                            try await EventKitService.shared.createQuickReminder(
                                                title: current.text,
                                                notes: "From Meetree meeting: \(m.title)",
                                                dueDate: Date().addingTimeInterval(3600)
                                            )
                                            withAnimation(EaseTokens.springAnimation) {
                                                remindedLocally = true
                                            }
                                            toastMsg = "Added to Apple Reminders"
                                            EaseHaptics.done()
                                        } catch {
                                            toastMsg = error.localizedDescription
                                        }
                                    }
                                } label: {
                                    Label(
                                        remindedLocally ? "Added to Apple Reminders" : "Remind Me on iPhone",
                                        systemImage: remindedLocally ? "checkmark.circle.fill" : "bell.badge"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(remindedLocally ? EaseTokens.green : EaseTokens.ink)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .background(remindedLocally ? EaseTokens.greenSoft : EaseTokens.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(remindedLocally ? EaseTokens.green.opacity(0.25) : EaseTokens.border, lineWidth: 0.8)
                                    )
                                }
                                .buttonStyle(.plain)

                                Button {
                                    EaseHaptics.done()
                                    withAnimation(EaseTokens.springAnimation) {
                                        current.status = current.status == "done" ? "open" : "done"
                                    }
                                    try? modelContext.save()
                                } label: {
                                    Label(
                                        current.status == "done" ? "Completed — Tap to Reopen" : "Mark as Completed",
                                        systemImage: current.status == "done" ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(current.status == "done" ? EaseTokens.ink : EaseTokens.green)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        } else if current.status != "done" {
                            Button {
                                EaseHaptics.tap()
                                toastMsg = "Nudged \(current.owner)"
                            } label: {
                                Label(
                                    "Nudge \(current.owner.split(separator: " ").first.map(String.init) ?? current.owner)",
                                    systemImage: "bell.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(EaseTokens.ink)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        // Open Comment Thread
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Comments")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(EaseTokens.ink)

                                if !current.comments.isEmpty {
                                    Text("\(current.comments.count)")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(EaseTokens.surfaceMuted)
                                        .clipShape(Capsule())
                                }
                                Spacer()
                            }

                            if current.comments.isEmpty {
                                Text("No comments yet. Share an update or question below.")
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                    .padding(.vertical, 4)
                            } else {
                                VStack(spacing: 14) {
                                    ForEach(Array(current.comments.enumerated()), id: \.element.id) { idx, comment in
                                        HStack(alignment: .top, spacing: 11) {
                                            Text(initials(for: comment.author))
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 30, height: 30)
                                                .background(EaseTokens.ink)
                                                .clipShape(Circle())

                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text(comment.author)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(EaseTokens.ink)
                                                    Text("· \(comment.timestamp)")
                                                        .font(.caption)
                                                        .foregroundStyle(EaseTokens.inkTertiary)
                                                }
                                                Text(comment.text)
                                                    .font(.subheadline)
                                                    .foregroundStyle(EaseTokens.ink.opacity(0.9))
                                                    .lineSpacing(3)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Spacer(minLength: 0)
                                        }

                                        if idx < current.comments.count - 1 {
                                            Divider().padding(.leading, 41)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .safeAreaInset(edge: .bottom) {
                    HStack(spacing: 10) {
                        TextField("Add a comment…", text: $newComment)
                            .font(.subheadline)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(EaseTokens.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(EaseTokens.border, lineWidth: 0.8))

                        Button {
                            let trimmed = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            var updated = current.comments
                            updated.append(TaskCommentDTO(author: currentOwnerName, text: trimmed, timestamp: "Just now"))
                            current.comments = updated
                            try? modelContext.save()
                            newComment = ""
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(newComment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? EaseTokens.inkTertiary : EaseTokens.coralDeep)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                path.append(EaseRoute.meetingMoM(m))
                            } label: {
                                Label("Open Meeting Minutes", systemImage: "doc.text")
                            }

                            if !assignedToMe {
                                Button {
                                    draftTitle = current.text
                                    withAnimation(EaseTokens.springAnimation) { isEditingTitle = true }
                                } label: {
                                    Label("Edit Task Title", systemImage: "pencil")
                                }

                                Divider()

                                Button(role: .destructive) {
                                    showDeleteConfirm = true
                                } label: {
                                    Label("Delete Task", systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(EaseTokens.ink)
                        }
                    }
                }
                .sheet(item: $activeSnippet) { snippet in
                    AudioSnippetSheetView(snippet: snippet)
                }
                .confirmationDialog("Delete this task?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                    Button("Delete Task", role: .destructive) {
                        modelContext.delete(current)
                        try? modelContext.save()
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
        }
        .navigationTitle("Task Details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statusCode(for status: ActionItemDisplayStatus) -> String {
        switch status {
        case .pending: return "open"
        case .inProgress: return "in_progress"
        case .completed: return "done"
        }
    }

    private func statusIcon(for status: ActionItemDisplayStatus) -> String {
        switch status {
        case .pending: return "circle"
        case .inProgress: return "clock.arrow.circlepath"
        case .completed: return "checkmark.circle.fill"
        }
    }

    private func statusColor(for status: ActionItemDisplayStatus) -> Color {
        switch status {
        case .pending: return EaseTokens.inkSecondary
        case .inProgress: return EaseTokens.lilacDeep
        case .completed: return EaseTokens.green
        }
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
        return letters.isEmpty ? "ME" : letters
    }

    private func formatMs(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Add Action Item Sheet
private struct AddActionItemSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    let defaultMeetingId: String
    let defaultOwner: String
    var lockedMeeting: Meeting? = nil

    @State private var text = ""
    @State private var selectedMeetingId = ""
    @State private var selectedOwner = ""
    @State private var selectedDue = "Due tomorrow"
    @State private var isImportant = false

    private let dueOptions = ["None", "Due today", "Due tomorrow", "Due this week", "Overdue"]

    private var ownerChoices: [String] {
        let me = AppSettings.currentOwnerDisplayName
        let participantNames = lockedMeeting?.participants.map(\.name) ?? []
        let combined = [me] + participantNames + ["Priya Nair", "Rohan Verma", "Kabir Malhotra", "Neha Joshi"]
        var seen = Set<String>()
        return combined.filter { seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Task") {
                    TextField("What needs to be done?", text: $text, axis: .vertical)
                        .lineLimit(2...4)
                    Toggle("Mark Important", isOn: $isImportant)
                        .tint(EaseTokens.coral)
                }

                Section("Assignment") {
                    Picker("Assign To", selection: $selectedOwner) {
                        ForEach(ownerChoices, id: \.self) { owner in
                            Text(owner).tag(owner)
                        }
                    }

                    Picker("Due Date", selection: $selectedDue) {
                        ForEach(dueOptions, id: \.self) { opt in
                            Text(opt).tag(opt)
                        }
                    }

                    if lockedMeeting == nil && !meetings.isEmpty {
                        Picker("Meeting", selection: $selectedMeetingId) {
                            ForEach(meetings) { m in
                                Text(m.title).tag(m.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        let targetMeeting = lockedMeeting ?? meetings.first(where: { $0.id == selectedMeetingId }) ?? meetings.first
                        let newItem = ActionItemRecord(
                            text: clean,
                            owner: selectedOwner,
                            assignedBy: AppSettings.currentOwnerDisplayName,
                            dueLabel: selectedDue == "None" ? nil : selectedDue,
                            important: isImportant
                        )
                        newItem.meeting = targetMeeting
                        modelContext.insert(newItem)
                        try? modelContext.save()
                        EaseHaptics.done()
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                selectedMeetingId = lockedMeeting?.id ?? (defaultMeetingId.isEmpty ? (meetings.first?.id ?? "") : defaultMeetingId)
                selectedOwner = defaultOwner
            }
        }
    }
}

#if DEBUG
#Preview("Action Items") {
    NavigationStack {
        ActionItemsView(meeting: EasePreviewData.sampleMeeting, path: .constant(NavigationPath()))
    }
    .modelContainer(EasePreviewData.container)
}
#endif

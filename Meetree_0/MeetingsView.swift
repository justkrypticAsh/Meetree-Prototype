import SwiftData
import SwiftUI

enum MeetingsSearchMode: String, CaseIterable, Identifiable {
    case keyword = "Keyword"
    case semantic = "Semantic"
    case ask = "Ask"
    var id: String { rawValue }
}

private enum MeetingsFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case linked = "Linked"
    case standalone = "Standalone"
    var id: String { rawValue }
}

private enum MeetingsLayoutMode: String, CaseIterable, Identifiable {
    case cards = "Deck"
    case list = "List"
    case grid = "Grid"
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .cards: return "rectangle.stack.fill"
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

private enum MeetingsSortOrder: String, CaseIterable, Identifiable {
    case recent = "Newest"
    case alphabetical = "Title A–Z"
    case mostTasks = "Most Tasks"
    var id: String { rawValue }
}

struct MeetingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var path: NavigationPath

    @Query(sort: \MeetingGroup.updatedAt, order: .reverse) private var groups: [MeetingGroup]
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    @State private var filter: MeetingsFilter = .all
    @State private var layoutMode: MeetingsLayoutMode = .cards
    @State private var sortOrder: MeetingsSortOrder = .recent
    @State private var expansionProgress: CGFloat = 0

    @State private var searchText = ""
    @State private var searchMode: MeetingsSearchMode = .keyword
    @State private var semanticResults: [(meeting: Meeting, score: Double)] = []
    @State private var isSearchingSemantic = false
    @State private var semanticError: String?

    @State private var askGroupId: String = ""
    @State private var askAnswer: AskResponseDTO?
    @State private var isAsking = false
    @State private var askError: String?

    @State private var renameTarget: Meeting?
    @State private var renameText = ""
    @State private var deleteTarget: Meeting?
    @State private var showNewMeetingSheet = false

    @Namespace private var filterNS

    var onStartRecording: (Meeting) -> Void

    private var effectiveExpansionProgress: CGFloat {
        filter == .linked ? 1 : expansionProgress
    }

    private var isStackExpanded: Bool {
        effectiveExpansionProgress > 0.5
    }

    private var sortedGroups: [MeetingGroup] {
        switch sortOrder {
        case .recent:
            return groups.sorted { $0.updatedAt > $1.updatedAt }
        case .alphabetical:
            return groups.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .mostTasks:
            return groups.sorted {
                $0.meetings.flatMap(\.actionItems).filter(\.isOpen).count >
                $1.meetings.flatMap(\.actionItems).filter(\.isOpen).count
            }
        }
    }

    private var standaloneMeetings: [Meeting] {
        let base = meetings.filter { $0.group == nil }
        switch sortOrder {
        case .recent:
            return base.sorted { $0.createdAt > $1.createdAt }
        case .alphabetical:
            return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .mostTasks:
            return base.sorted {
                $0.actionItems.filter(\.isOpen).count > $1.actionItems.filter(\.isOpen).count
            }
        }
    }

    private var keywordFilteredMeetings: [Meeting] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return meetings }
        return meetings.filter { m in
            m.title.localizedCaseInsensitiveContains(q) ||
            m.summary.localizedCaseInsensitiveContains(q) ||
            m.typedNotes.localizedCaseInsensitiveContains(q) ||
            m.segments.contains(where: { $0.text.localizedCaseInsensitiveContains(q) }) ||
            m.decisions.contains(where: { $0.text.localizedCaseInsensitiveContains(q) }) ||
            m.openQuestions.contains(where: { $0.text.localizedCaseInsensitiveContains(q) }) ||
            m.actionItems.contains(where: { $0.text.localizedCaseInsensitiveContains(q) }) ||
            m.attachments.contains(where: { $0.extractedOCRText.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Bubble Filters (All, Linked, Standalone) — matches Screenshot 6
                    HStack(spacing: 8) {
                        ForEach(MeetingsFilter.allCases) { item in
                            let active = filter == item
                            Button {
                                EaseHaptics.tap()
                                withAnimation(EaseTokens.springAnimation) {
                                    filter = item
                                }
                            } label: {
                                Text(item.rawValue)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(active ? .white : EaseTokens.inkSecondary)
                                    .padding(.horizontal, 14)
                                    .frame(height: 34)
                                    .background {
                                        ZStack {
                                            Capsule()
                                                .fill(EaseTokens.surface)
                                                .overlay(Capsule().stroke(EaseTokens.border, lineWidth: 1))
                                            if active {
                                                Capsule()
                                                    .fill(EaseTokens.ink)
                                                    .matchedGeometryEffect(id: "meetingsFilter", in: filterNS)
                                            }
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.bottom, 16)

                    // Search Mode Controls when searching
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || searchMode != .keyword {
                        VStack(spacing: 12) {
                            Picker("Search Mode", selection: $searchMode) {
                                ForEach(MeetingsSearchMode.allCases) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)

                            if searchMode == .ask {
                                HStack {
                                    Text("Scope")
                                        .font(.subheadline)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                    Spacer()
                                    Picker("Scope", selection: $askGroupId) {
                                        Text("All Meetings").tag("")
                                        ForEach(groups) { g in
                                            Text(g.name).tag(g.id)
                                        }
                                    }
                                    .tint(EaseTokens.coralDeep)
                                }

                                Button {
                                    runAskQuery()
                                } label: {
                                    Label(isAsking ? "Thinking…" : "Ask Across Meetings", systemImage: "sparkles")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(EaseTokens.coralBentoGradient)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAsking)
                            } else if searchMode == .semantic {
                                Button {
                                    runSemanticSearch()
                                } label: {
                                    Label(isSearchingSemantic ? "Searching…" : "Run Semantic Search", systemImage: "magnifyingglass")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(EaseTokens.coralBentoGradient)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearchingSemantic)
                            }
                        }
                        .padding(14)
                        .easeCard(cornerRadius: 18)
                        .padding(.bottom, 16)
                    }

                    // Active Search / Ask or Main Empty / Populated Content
                    if searchMode == .ask && (!searchText.isEmpty || askAnswer != nil || askError != nil) {
                        askResultsSection
                    } else if searchMode == .semantic && (!searchText.isEmpty || !semanticResults.isEmpty || semanticError != nil) {
                        semanticResultsSection
                    } else if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        SectionHeaderRow(title: "MATCHES", trailingText: "\(keywordFilteredMeetings.count)")
                        if keywordFilteredMeetings.isEmpty {
                            emptySearchCard("No meetings matched “\(searchText)”.")
                        } else {
                            VStack(spacing: 10) {
                                ForEach(keywordFilteredMeetings) { m in
                                    meetingCardRow(m)
                                }
                            }
                        }
                    } else if groups.isEmpty && standaloneMeetings.isEmpty {
                        // Screenshot 6: First-User Mascot Empty State
                        firstUserEmptyMeetingsView
                    } else {
                        if filter != .standalone {
                            SectionHeaderRow(title: "Linked Meetings", trailingText: "\(sortedGroups.count)")
                            if sortedGroups.isEmpty {
                                emptySearchCard("No linked meeting groups yet.")
                                    .padding(.bottom, 20)
                            } else {
                                switch layoutMode {
                                case .cards:
                                    linkedCardsDeck(sortedGroups)
                                case .list:
                                    VStack(spacing: 10) {
                                        ForEach(sortedGroups) { group in
                                            Button {
                                                path.append(EaseRoute.groupOverview(group))
                                            } label: {
                                                HStack(spacing: 12) {
                                                    Image(systemName: "rectangle.stack.fill")
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(EaseTokens.coralDeep)
                                                        .frame(width: 36, height: 36)
                                                        .background(EaseTokens.coralSoft)
                                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(group.name)
                                                            .font(.subheadline.weight(.bold))
                                                            .foregroundStyle(EaseTokens.ink)
                                                        Text("\(group.meetings.count) meetings · \(group.meetings.flatMap(\.actionItems).filter(\.isOpen).count) open")
                                                            .font(.caption)
                                                            .foregroundStyle(EaseTokens.inkSecondary)
                                                    }
                                                    Spacer()
                                                    Image(systemName: "chevron.right")
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(EaseTokens.inkTertiary)
                                                }
                                                .padding(14)
                                                .easeCard()
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.bottom, 22)
                                case .grid:
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                        ForEach(Array(sortedGroups.enumerated()), id: \.element.id) { idx, group in
                                            ThreadDeckCardView(group: group, index: idx, expansionProgress: 1) {
                                                path.append(EaseRoute.groupOverview(group))
                                            }
                                        }
                                    }
                                    .padding(.bottom, 22)
                                }
                            }
                        }

                        if filter != .linked {
                            SectionHeaderRow(title: "Standalone", trailingText: "\(standaloneMeetings.count)")
                            if standaloneMeetings.isEmpty {
                                emptySearchCard("No standalone meetings yet.")
                            } else {
                                switch layoutMode {
                                case .cards, .list:
                                    VStack(spacing: 10) {
                                        ForEach(standaloneMeetings) { m in
                                            meetingCardRow(m)
                                        }
                                    }
                                case .grid:
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                        ForEach(standaloneMeetings) { m in
                                            MeetingCardView(meeting: m, showAgendaChevron: false) {
                                                openMeeting(m)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("Meetings")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "Search or ask across meetings"
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showNewMeetingSheet = true
                    } label: {
                        Label("New Meeting", systemImage: "plus")
                    }

                    Section("View") {
                        ForEach(MeetingsLayoutMode.allCases) { mode in
                            Button {
                                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                                    layoutMode = mode
                                }
                            } label: {
                                Label(mode.rawValue, systemImage: layoutMode == mode ? "checkmark" : mode.icon)
                            }
                        }
                    }

                    Section("Sort By") {
                        ForEach(MeetingsSortOrder.allCases) { order in
                            Button {
                                withAnimation(EaseTokens.springAnimation) {
                                    sortOrder = order
                                }
                            } label: {
                                if sortOrder == order {
                                    Label(order.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(order.rawValue)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                }
                .accessibilityLabel("View and sort options")
            }
        }
        .sheet(isPresented: $showNewMeetingSheet) {
            NewMeetingSheet { created in
                onStartRecording(created)
            }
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
    }

    // MARK: - Screenshot 6 Mascot Empty State
    private var firstUserEmptyMeetingsView: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 48)

            MeetreeMascotView(
                pose: .happy,
                size: 168,
                style: .float,
                auraColor: EaseTokens.lilac
            )

            VStack(spacing: 8) {
                Text("No meetings yet")
                    .font(.title2.weight(.heavy))
                    .tracking(-0.4)
                    .foregroundStyle(EaseTokens.ink)

                Text("Record a meeting or import a file to get a summary, transcript and action items.")
                    .font(.subheadline)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Button {
                EaseHaptics.tap()
                showNewMeetingSheet = true
            } label: {
                Text("New meeting")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .frame(height: 48)
                    .background(EaseTokens.ink)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 5)
            }
            .buttonStyle(.plain)
            .padding(.top, 6)

            Spacer(minLength: 48)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Stacked Folder Deck
    @ViewBuilder
    private func linkedCardsDeck(_ active: [MeetingGroup]) -> some View {
        let progress = effectiveExpansionProgress
        let allowCollapse = filter != .linked

        VStack(spacing: -18 + (30 * progress)) {
            ForEach(Array(active.enumerated()), id: \.element.id) { idx, group in
                ThreadDeckCardView(
                    group: group,
                    index: idx,
                    expansionProgress: progress
                ) {
                    if !isStackExpanded && allowCollapse {
                        withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                            expansionProgress = 1
                        }
                    } else {
                        path.append(EaseRoute.groupOverview(group))
                    }
                }
                .zIndex(Double(idx + 1))
            }
        }
        .padding(.bottom, 12)

        if allowCollapse && active.count > 1 {
            Button {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    expansionProgress = isStackExpanded ? 0 : 1
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isStackExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.bold))
                    Text(isStackExpanded ? "Collapse stack" : "Expand stack")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(EaseTokens.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 14)
        }
    }

    private func meetingCardRow(_ meeting: Meeting) -> some View {
        MeetingCardView(meeting: meeting) {
            openMeeting(meeting)
        }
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

    private func emptySearchCard(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(EaseTokens.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .easeCard()
    }

    private func openMeeting(_ meeting: Meeting) {
        let route: EaseRoute = meeting.processingStatus == "completed"
            ? .meetingMoM(meeting)
            : .processing(meeting)
        path.append(route)
    }

    @ViewBuilder
    private var semanticResultsSection: some View {
        SectionHeaderRow(title: "SEMANTIC MATCHES")
        if let semanticError {
            Text(semanticError)
                .font(.footnote)
                .foregroundStyle(EaseTokens.red)
                .padding(14)
                .easeCard()
        } else if semanticResults.isEmpty {
            emptySearchCard("Enter a query and tap Run Semantic Search.")
        } else {
            VStack(spacing: 10) {
                ForEach(semanticResults, id: \.meeting.id) { item in
                    meetingCardRow(item.meeting)
                }
            }
        }
    }

    @ViewBuilder
    private var askResultsSection: some View {
        SectionHeaderRow(title: "ANSWER")
        if let askError {
            Text(askError)
                .font(.footnote)
                .foregroundStyle(EaseTokens.red)
                .padding(14)
                .easeCard()
        } else if let ans = askAnswer {
            VStack(alignment: .leading, spacing: 12) {
                Text(ans.answer)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(EaseTokens.smokedSlateGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                ForEach(ans.citations) { cit in
                    Button {
                        if let m = meetings.first(where: { $0.id == cit.meeting_id }) {
                            path.append(EaseRoute.meetingMoM(m))
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cit.meeting_title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                            Text("“\(cit.evidence)”")
                                .font(.caption)
                                .italic()
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .easeCard()
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            emptySearchCard("Tap Ask Across Meetings to query your meeting memory.")
        }
    }

    private func runSemanticSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        let searchableMeetings = meetings.filter { $0.processingStatus == "completed" && !$0.summary.isEmpty }
        guard !searchableMeetings.isEmpty else {
            semanticError = "No completed meetings to search yet."
            return
        }

        isSearchingSemantic = true
        semanticError = nil

        Task {
            do {
                let targetMeetings = Array(searchableMeetings.prefix(30))
                var textsToEmbed = [query]
                for m in targetMeetings {
                    textsToEmbed.append("\(m.title)\n\(m.summary)\n\(m.keyPoints.joined(separator: " "))")
                }
                let resp = try await BackendClient.shared.embedTexts(textsToEmbed)
                let vectors = resp.embeddings
                guard let qVec = vectors.first, vectors.count == textsToEmbed.count else {
                    throw BackendError.decodingError("Embedding vector count mismatch.")
                }

                var scored: [(Meeting, Double)] = []
                for (idx, m) in targetMeetings.enumerated() {
                    let docVec = vectors[idx + 1]
                    let score = cosineSimilarity(qVec, docVec)
                    scored.append((m, score))
                }
                semanticResults = scored.sorted { $0.1 > $1.1 }
            } catch {
                semanticError = error.localizedDescription
            }
            isSearchingSemantic = false
        }
    }

    private func runAskQuery() {
        let question = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }

        let targetGroup = groups.first(where: { $0.id == askGroupId })
        let scopeMeetings = (targetGroup?.meetings ?? meetings)
            .filter { $0.processingStatus == "completed" }
            .sorted { $0.createdAt > $1.createdAt }

        guard !scopeMeetings.isEmpty else {
            askError = "Record at least one completed meeting before asking."
            return
        }

        isAsking = true
        askError = nil

        let contextDTOs = scopeMeetings.prefix(15).map { m in
            AskMeetingContextDTO(
                meeting_id: m.id,
                meeting_title: m.title,
                created_at: ISO8601DateFormatter().string(from: m.createdAt),
                summary: m.summary,
                key_points: m.keyPoints,
                decisions: m.decisions,
                open_questions: m.openQuestions,
                action_items: m.actionItems.map {
                    ActionItemDTO(text: $0.text, evidence: $0.evidence, time_ms: $0.timeMs, status: $0.status, uncertain: $0.uncertain)
                }
            )
        }

        Task {
            do {
                askAnswer = try await BackendClient.shared.askMeetings(
                    question: question,
                    groupBrief: targetGroup?.toRunningBriefDTO(),
                    meetings: contextDTOs
                )
            } catch {
                askError = error.localizedDescription
            }
            isAsking = false
        }
    }

    private func cosineSimilarity(_ a: [Double], _ b: [Double]) -> Double {
        let count = min(a.count, b.count)
        guard count > 0 else { return 0 }
        var dot = 0.0, magA = 0.0, magB = 0.0
        for i in 0..<count {
            dot += a[i] * b[i]
            magA += a[i] * a[i]
            magB += b[i] * b[i]
        }
        let denom = sqrt(magA) * sqrt(magB)
        return denom > 0 ? dot / denom : 0
    }
}

#if DEBUG
#Preview("Meetings") {
    NavigationStack {
        MeetingsView(path: .constant(NavigationPath())) { _ in }
    }
    .modelContainer(EasePreviewData.container)
}
#endif

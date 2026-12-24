import EventKit
import SwiftData
import SwiftUI

enum CalendarScopeView: String, CaseIterable, Identifiable {
    case month = "Month"
    case day = "Day"
    var id: String { rawValue }
}

private struct IdentifiableEventWrapper: Identifiable {
    let event: EKEvent
    var id: String { event.eventIdentifier ?? UUID().uuidString }
}

struct CalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ek = EventKitService.shared
    @Query(sort: \MeetingGroup.updatedAt, order: .reverse) private var groups: [MeetingGroup]
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    var embeddedInStack: Bool = false
    @State private var scopeView: CalendarScopeView = .day
    @State private var selectedDate: Date = Date()
    @State private var showScheduleSheet = false
    @State private var activeEventWrapper: IdentifiableEventWrapper?
    @State private var reschedulingEventWrapper: IdentifiableEventWrapper?
    @State private var momFallbackMeeting: Meeting?
    @State private var reminderStatus: String?

    var onStartFromEvent: ((_ title: String, _ participants: [ParticipantContact], _ group: MeetingGroup?, _ eventId: String?) -> Void)?
    var onOpenMoM: ((Meeting) -> Void)? = nil

    private let timelineStartHour = 0
    private let timelineEndHour = 24
    private let dayHourHeight: CGFloat = 68

    private var calendar: Calendar { Calendar.current }

    private var calendarSourceEvents: [EKEvent] {
        ek.allCalendarEvents.isEmpty ? ek.upcomingEvents : ek.allCalendarEvents
    }

    private var gmtLabel: String {
        let seconds = TimeZone.current.secondsFromGMT()
        let sign = seconds >= 0 ? "+" : "-"
        let absSeconds = abs(seconds)
        let hours = absSeconds / 3600
        let mins = (absSeconds % 3600) / 60
        if mins == 0 {
            return "GMT\(sign)\(hours)"
        }
        return String(format: "GMT%@%d:%02d", sign, hours, mins)
    }

    private var currentMonthTitle: String {
        selectedDate.formatted(.dateTime.month(.wide).year())
    }

    private var selectedDayEvents: [EKEvent] {
        calendarSourceEvents
            .filter { calendar.isDate($0.startDate, inSameDayAs: selectedDate) }
            .sorted { $0.startDate < $1.startDate }
    }

    private var selectedDayStandaloneCompletedMeetings: [Meeting] {
        let matchedIds = Set(selectedDayEvents.compactMap { completedMeeting(for: $0)?.id })
        return meetings.filter {
            $0.processingStatus == "completed"
            && calendar.isDate($0.createdAt, inSameDayAs: selectedDate)
            && !matchedIds.contains($0.id)
        }
    }

    private func completedMeeting(for event: EKEvent) -> Meeting? {
        if let eid = event.eventIdentifier,
           let direct = meetings.first(where: { $0.calendarEventIdentifier == eid && $0.processingStatus == "completed" }) {
            return direct
        }
        let cleanTitle = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        return meetings.first {
            $0.processingStatus == "completed"
            && calendar.isDate($0.createdAt, inSameDayAs: event.startDate)
            && $0.title.localizedCaseInsensitiveCompare(cleanTitle) == .orderedSame
        }
    }

    private func openMoM(_ meeting: Meeting) {
        if let onOpenMoM {
            onOpenMoM(meeting)
        } else {
            momFallbackMeeting = meeting
        }
    }

    private func handleEventTap(_ event: EKEvent) {
        EaseHaptics.tap()
        if let completed = completedMeeting(for: event) {
            openMoM(completed)
        } else {
            activeEventWrapper = IdentifiableEventWrapper(event: event)
        }
    }

    private func deleteEvent(_ event: EKEvent) {
        Task {
            do {
                try await ek.deleteScheduledEvent(event)
                EaseHaptics.done()
            } catch {
                ek.lastError = error.localizedDescription
            }
        }
    }

    private var weekDates: [Date] {
        let weekday = calendar.component(.weekday, from: selectedDate)
        let startOfWeek = calendar.date(byAdding: .day, value: -(weekday - 1), to: calendar.startOfDay(for: selectedDate)) ?? selectedDate
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: startOfWeek) }
    }

    private var monthMeta: (firstWeekday: Int, daysInMonth: Int, monthStart: Date) {
        let comps = calendar.dateComponents([.year, .month], from: selectedDate)
        let year = comps.year ?? 2026
        let month = comps.month ?? 12
        let firstOfMonth = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? selectedDate
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth) - 1
        let daysInMonth = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 30
        return (firstWeekday, daysInMonth, firstOfMonth)
    }

    var body: some View {
        if embeddedInStack {
            calendarBody
        } else {
            NavigationStack {
                calendarBody
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }
                        }
                    }
            }
        }
    }

    private var calendarBody: some View {
        VStack(spacing: 0) {
            Picker("Schedule View", selection: $scopeView.animation(EaseTokens.springAnimation)) {
                ForEach(CalendarScopeView.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 10)

            if let reminderStatus {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill")
                        .foregroundStyle(EaseTokens.green)
                    Text(reminderStatus)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(EaseTokens.greenSoft)
            }

            if !ek.hasCalendarAccess {
                calendarAccessPrompt
            }

            switch scopeView {
            case .month:
                monthView
            case .day:
                dayView
            }
        }
        .background(EaseTokens.surface.ignoresSafeArea())
        .navigationTitle(currentMonthTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if ek.hasCalendarAccess {
                    Button {
                        EaseHaptics.tap()
                        ek.loadEvents(from: calendar.startOfDay(for: Date()), daysAhead: 30)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(EaseTokens.ink)
                    }
                    .accessibilityLabel("Sync Calendar")
                }

                Button {
                    EaseHaptics.tap()
                    showScheduleSheet = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(EaseTokens.ink)
                }
                .accessibilityLabel("Schedule meeting")
            }
        }
        .sheet(isPresented: $showScheduleSheet) {
            ScheduleMeetingSheet(
                groups: groups,
                standaloneMeetings: meetings.filter { $0.group == nil },
                defaultDate: selectedDate
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
        .sheet(item: $activeEventWrapper) { wrapper in
            ScheduledEventDetailSheet(
                event: wrapper.event,
                linkedGroup: ek.metadata(for: wrapper.event.eventIdentifier)?.groupId.flatMap { gid in groups.first(where: { $0.id == gid }) },
                participants: ek.metadata(for: wrapper.event.eventIdentifier)?.participants ?? [],
                onStartRecording: {
                    let meta = ek.metadata(for: wrapper.event.eventIdentifier)
                    let group = meta?.groupId.flatMap { gid in groups.first(where: { $0.id == gid }) }
                    dismiss()
                    onStartFromEvent?(
                        wrapper.event.title ?? "Meeting",
                        meta?.participants ?? [],
                        group,
                        wrapper.event.eventIdentifier
                    )
                },
                onAddReminder: {
                    addReminderForEvent(wrapper.event)
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
        .sheet(item: $reschedulingEventWrapper) { wrapper in
            RescheduleEventSheet(event: wrapper.event, groups: groups)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .sheet(item: $momFallbackMeeting) { meeting in
            NavigationStack {
                MeetingMoMView(meeting: meeting)
            }
        }
        .onAppear {
            ek.loadEvents(from: calendar.startOfDay(for: Date()), daysAhead: 60)
        }
    }

    private var calendarAccessPrompt: some View {
        HStack(spacing: 12) {
            AppleCalendarLogoBadge(size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sync Apple Calendar")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(EaseTokens.ink)
                Text("Meetings scheduled here save straight to Calendar.")
                    .font(.caption)
                    .foregroundStyle(EaseTokens.inkSecondary)
            }
            Spacer()
            Button(ek.needsCalendarSettingsRedirect ? "Settings" : "Connect") {
                if ek.needsCalendarSettingsRedirect {
                    ek.openSystemSettings()
                } else {
                    Task { _ = await ek.requestCalendarAccess() }
                }
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(EaseTokens.coralDeep)
            .clipShape(Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(EaseTokens.bg)
    }

    // MARK: - Month View (Matches Meetree_IOS CalendarScreen)
    private var monthView: some View {
        VStack(spacing: 0) {
            let meta = monthMeta
            let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"], id: \.self) { wd in
                    Text(wd)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(EaseTokens.inkSecondary)
                        .frame(height: 20)
                }

                ForEach(0..<meta.firstWeekday, id: \.self) { idx in
                    Color.clear.frame(height: 42).id("blank-\(idx)")
                }

                ForEach(0..<meta.daysInMonth, id: \.self) { offset in
                    let dayDate = calendar.date(byAdding: .day, value: offset, to: meta.monthStart) ?? selectedDate
                    let day = calendar.component(.day, from: dayDate)
                    let isToday = calendar.isDateInToday(dayDate)
                    let isSelected = calendar.isDate(dayDate, inSameDayAs: selectedDate)
                    let dayEvents = calendarSourceEvents.filter { calendar.isDate($0.startDate, inSameDayAs: dayDate) }
                    let completedCount = meetings.filter {
                        $0.processingStatus == "completed" && calendar.isDate($0.createdAt, inSameDayAs: dayDate)
                    }.count
                    let dotCount = max(dayEvents.count, completedCount)

                    Button {
                        EaseHaptics.tap()
                        withAnimation(EaseTokens.springAnimation) {
                            selectedDate = dayDate
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Text("\(day)")
                                .font(.subheadline.weight(isToday || isSelected ? .bold : .regular).monospacedDigit())
                                .foregroundStyle(
                                    isToday ? .white : (isSelected ? EaseTokens.coralDeep : EaseTokens.ink)
                                )
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle()
                                        .fill(
                                            isToday
                                                ? EaseTokens.coral
                                                : (isSelected ? EaseTokens.coralSoft : .clear)
                                        )
                                )

                            HStack(spacing: 3) {
                                ForEach(0..<min(3, dotCount), id: \.self) { _ in
                                    Circle()
                                        .fill(EaseTokens.coralDeep)
                                        .frame(width: 4.5, height: 4.5)
                                }
                            }
                            .frame(height: 5)
                        }
                        .frame(height: 42)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            Divider()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center) {
                        Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EaseTokens.ink)

                        if calendar.isDateInToday(selectedDate) {
                            Text("Today")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(EaseTokens.coralSoft)
                                .clipShape(Capsule())
                        }

                        Spacer()

                        let totalDayCount = selectedDayEvents.count + selectedDayStandaloneCompletedMeetings.count
                        if totalDayCount > 0 {
                            Text("\(totalDayCount) \(totalDayCount == 1 ? "meeting" : "meetings")")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                    }
                    .frame(minHeight: 24)

                    if selectedDayEvents.isEmpty && selectedDayStandaloneCompletedMeetings.isEmpty {
                        Button {
                            showScheduleSheet = true
                        } label: {
                            HStack(spacing: 14) {
                                MeetreeMascotView(pose: .thinking, size: 70, style: .float)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("No meetings scheduled")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(EaseTokens.ink)
                                    Text("Tap + to schedule on Apple Calendar")
                                        .font(.caption)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                }
                                Spacer()
                            }
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            .background(EaseTokens.bg)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(selectedDayEvents, id: \.eventIdentifier) { event in
                                monthMeetingRow(event)
                            }
                            ForEach(selectedDayStandaloneCompletedMeetings) { meeting in
                                MeetingCardView(
                                    meeting: meeting,
                                    showAgendaChevron: !meeting.agendaPoints.isEmpty
                                ) {
                                    EaseHaptics.tap()
                                    openMoM(meeting)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private func monthMeetingRow(_ event: EKEvent) -> some View {
        let meta = ek.metadata(for: event.eventIdentifier)
        let linkedGroup = meta?.groupId.flatMap { gid in groups.first(where: { $0.id == gid }) }
        let matchedMoM = completedMeeting(for: event)
        let isCompleted = matchedMoM != nil || event.endDate < Date()

        return CalendarMeetingCardView(
            event: event,
            groupName: linkedGroup?.name,
            participants: meta?.participants.map(\.name) ?? [],
            agendaPoints: parsedAgendaLines(from: event, meta: meta),
            venue: parsedVenue(from: event, meta: meta),
            recurrence: meta?.recurrence,
            isCompleted: isCompleted,
            hasMoM: matchedMoM != nil,
            onTap: {
                handleEventTap(event)
            },
            onReschedule: {
                reschedulingEventWrapper = IdentifiableEventWrapper(event: event)
            },
            onDelete: {
                deleteEvent(event)
            }
        )
    }

    private func parsedAgendaLines(from event: EKEvent, meta: ScheduledMeetingLinkMetadata?) -> [String] {
        if let raw = meta?.agenda?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return splitAgendaPoints(raw)
        }
        guard let notes = event.notes else { return [] }
        for line in notes.components(separatedBy: .newlines) {
            if line.hasPrefix("Agenda:") {
                let raw = String(line.dropFirst("Agenda:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return splitAgendaPoints(raw)
            }
        }
        return []
    }

    private func splitAgendaPoints(_ raw: String) -> [String] {
        raw
            .components(separatedBy: .newlines)
            .flatMap { $0.components(separatedBy: ";") }
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "•-–*"))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }

    private func parsedVenue(from event: EKEvent, meta: ScheduledMeetingLinkMetadata?) -> String {
        if let v = meta?.venue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
            return v
        }
        return event.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // MARK: - Day View (Compact Week Strip + Hourly Timeline matching Meetree_IOS)
    private var dayView: some View {
        VStack(spacing: 0) {
            // Compact "patli si patti" day switcher strip
            HStack(spacing: 4) {
                ForEach(weekDates, id: \.self) { date in
                    let isToday = calendar.isDateInToday(date)
                    let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
                    let hasMeeting = calendarSourceEvents.contains { calendar.isDate($0.startDate, inSameDayAs: date) }
                        || meetings.contains { $0.processingStatus == "completed" && calendar.isDate($0.createdAt, inSameDayAs: date) }

                    Button {
                        EaseHaptics.tap()
                        withAnimation(EaseTokens.springAnimation) {
                            selectedDate = date
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(date.formatted(.dateTime.weekday(.narrow)))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(isSelected ? EaseTokens.coralDeep : EaseTokens.inkSecondary)

                            Text("\(calendar.component(.day, from: date))")
                                .font(.caption.weight(isSelected || isToday ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(
                                    isToday ? .white : (isSelected ? EaseTokens.coralDeep : EaseTokens.ink)
                                )
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle()
                                        .fill(
                                            isToday
                                                ? EaseTokens.coral
                                                : (isSelected ? EaseTokens.coralSoft : .clear)
                                        )
                                )

                            Circle()
                                .fill(hasMeeting ? EaseTokens.coral : .clear)
                                .frame(width: 3.5, height: 3.5)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            Divider()

            HStack(spacing: 0) {
                Text(gmtLabel)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(EaseTokens.inkTertiary)
                    .frame(width: 56, alignment: .center)

                Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .padding(.leading, 6)

                Spacer()

                if !calendar.isDateInToday(selectedDate) {
                    Button("Today") {
                        withAnimation(EaseTokens.springAnimation) {
                            selectedDate = Date()
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EaseTokens.coralDeep)
                    .padding(.trailing, 16)
                }
            }
            .frame(minHeight: 28)
            .padding(.vertical, 5)
            .background(EaseTokens.bg.opacity(0.65))

            Divider()

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    GeometryReader { geo in
                        let gutterWidth: CGFloat = 56
                        let rightPadding: CGFloat = 14
                        let blockWidth = max(120, geo.size.width - gutterWidth - rightPadding - 6)

                        ZStack(alignment: .topLeading) {
                            VStack(spacing: 0) {
                                ForEach(timelineStartHour...timelineEndHour, id: \.self) { hour in
                                    HStack(spacing: 0) {
                                        Text(String(format: "%02d:00", hour % 24))
                                            .font(.caption2.weight(.medium).monospacedDigit())
                                            .foregroundStyle(EaseTokens.inkTertiary)
                                            .frame(width: gutterWidth, alignment: .trailing)
                                            .padding(.trailing, 8)
                                            .offset(y: -dayHourHeight / 2 + 2)

                                        VStack(spacing: 0) {
                                            Divider()
                                            Spacer()
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: dayHourHeight)
                                    }
                                    .id("hour-\(hour)")
                                }
                            }

                            // Current time indicator when viewing Today
                            if calendar.isDateInToday(selectedDate),
                               let nowY = currentTimeYOffset(hourHeight: dayHourHeight) {
                                HStack(spacing: 4) {
                                    Text(currentTime24h())
                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2.5)
                                        .background(EaseTokens.coral)
                                        .clipShape(Capsule())
                                        .frame(width: gutterWidth - 4, alignment: .trailing)

                                    Circle()
                                        .fill(EaseTokens.coral)
                                        .frame(width: 7, height: 7)

                                    Rectangle()
                                        .fill(EaseTokens.coral)
                                        .frame(height: 1.5)
                                }
                                .padding(.trailing, rightPadding)
                                .offset(y: nowY - 9)
                            }

                            // Full-width duration-proportional meeting boxes (Dark Plum Theme)
                            ForEach(selectedDayEvents, id: \.eventIdentifier) { event in
                                let startComps = calendar.dateComponents([.hour, .minute], from: event.startDate)
                                let startMinutes = (startComps.hour ?? 9) * 60 + (startComps.minute ?? 0)
                                let durationMinutes = max(30, Int(event.endDate.timeIntervalSince(event.startDate) / 60))
                                let y = CGFloat(max(0, startMinutes - timelineStartHour * 60)) / 60.0 * dayHourHeight
                                let h = max(44, CGFloat(durationMinutes) / 60.0 * dayHourHeight)
                                let matchedMoM = completedMeeting(for: event)
                                let isCompleted = matchedMoM != nil || event.endDate < Date()

                                Button {
                                    handleEventTap(event)
                                } label: {
                                    HStack(spacing: 0) {
                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                            .fill(isCompleted ? EaseTokens.green : EaseTokens.coral)
                                            .frame(width: 3.5)
                                            .padding(.vertical, 6)
                                            .padding(.leading, 5)

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(alignment: .center, spacing: 6) {
                                                Text(event.title ?? "Meeting")
                                                    .font(.subheadline.weight(.bold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)

                                                Spacer(minLength: 4)

                                                if isCompleted {
                                                    Label("Completed", systemImage: "checkmark.circle.fill")
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundStyle(EaseTokens.greenSoft)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(EaseTokens.green.opacity(0.32))
                                                        .clipShape(Capsule())
                                                } else {
                                                    Text("\(durationMinutes)m")
                                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                                        .foregroundStyle(.white.opacity(0.86))
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 2)
                                                        .background(.white.opacity(0.16))
                                                        .clipShape(Capsule())
                                                }
                                            }

                                            Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))")
                                                .font(.caption.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(.white.opacity(0.76))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                    }
                                    .frame(width: blockWidth, height: h, alignment: .topLeading)
                                    .background(
                                        LinearGradient(
                                            colors: [Color(hex: 0x450C26), Color(hex: 0x5E1738)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(.white.opacity(0.18), lineWidth: 0.75)
                                    )
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if let matchedMoM {
                                        Button {
                                            openMoM(matchedMoM)
                                        } label: {
                                            Label("View Minutes (MoM)", systemImage: "doc.text.fill")
                                        }
                                    }
                                    Button {
                                        reschedulingEventWrapper = IdentifiableEventWrapper(event: event)
                                    } label: {
                                        Label("Reschedule", systemImage: "calendar.badge.clock")
                                    }
                                    Button(role: .destructive) {
                                        deleteEvent(event)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .offset(x: gutterWidth + 6, y: y)
                            }
                        }
                    }
                    .frame(height: CGFloat(timelineEndHour - timelineStartHour + 1) * dayHourHeight + 24)
                    .padding(.top, 10)
                }
                .onAppear {
                    proxy.scrollTo("hour-8", anchor: .top)
                }
            }
        }
    }

    private func currentTime24h() -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: Date())
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    private func currentTimeYOffset(hourHeight: CGFloat) -> CGFloat? {
        let comps = calendar.dateComponents([.hour, .minute], from: Date())
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        guard hour >= timelineStartHour && hour <= timelineEndHour else { return nil }
        let deltaMinutes = (hour - timelineStartHour) * 60 + minute
        return CGFloat(deltaMinutes) / 60.0 * hourHeight
    }

    private func addReminderForEvent(_ event: EKEvent) {
        Task {
            do {
                let alertDate = event.startDate.addingTimeInterval(-15 * 60)
                try await ek.createQuickReminder(
                    title: "Prepare for: \(event.title ?? "Meeting")",
                    notes: "Scheduled via Meetree",
                    dueDate: alertDate > Date() ? alertDate : event.startDate
                )
                reminderStatus = "Reminder saved to Apple Reminders."
                EaseHaptics.done()
            } catch {
                reminderStatus = error.localizedDescription
            }
        }
    }
}

// MARK: - Scheduled Event Detail Sheet (Matches Meetree_IOS ScheduledMeetingDetailSheet)
private struct ScheduledEventDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let event: EKEvent
    let linkedGroup: MeetingGroup?
    let participants: [ParticipantContact]
    let onStartRecording: () -> Void
    let onAddReminder: () -> Void

    private var durationMinutes: Int {
        max(15, Int(event.endDate.timeIntervalSince(event.startDate) / 60))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(event.title ?? "Scheduled Meeting")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(EaseTokens.ink)
                            .padding(.horizontal, 4)
                            .padding(.top, 4)

                        VStack(spacing: 0) {
                            detailRow(
                                icon: "clock.fill",
                                iconBg: EaseTokens.amberSoft,
                                iconColor: EaseTokens.amber,
                                label: "Time",
                                value: "\(event.startDate.formatted(date: .abbreviated, time: .shortened))"
                            )

                            Divider().padding(.leading, 54)

                            detailRow(
                                icon: "timer",
                                iconBg: EaseTokens.lilacSoft,
                                iconColor: EaseTokens.lilacDeep,
                                label: "Duration",
                                value: "\(durationMinutes) min"
                            )

                            if let linkedGroup {
                                Divider().padding(.leading, 54)
                                detailRow(
                                    icon: "folder.fill",
                                    iconBg: EaseTokens.greenSoft,
                                    iconColor: EaseTokens.green,
                                    label: "Linked Group",
                                    value: linkedGroup.name
                                )
                            }

                            if let loc = event.location, !loc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Divider().padding(.leading, 54)
                                detailRow(
                                    icon: "mappin.and.ellipse",
                                    iconBg: EaseTokens.coralSoft,
                                    iconColor: EaseTokens.coralDeep,
                                    label: "Venue",
                                    value: loc
                                )
                            }

                            if !participants.isEmpty {
                                Divider().padding(.leading, 54)
                                HStack(spacing: 12) {
                                    Image(systemName: "person.2.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(EaseTokens.green)
                                        .frame(width: 28, height: 28)
                                        .background(EaseTokens.greenSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    Text("Participants")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)
                                    Spacer()
                                    AvatarStack(participants: participants.map(\.name), borderColor: EaseTokens.surface)
                                    Text("\(participants.count)")
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                            }
                        }
                        .easeCard(cornerRadius: 22)

                        Button {
                            dismiss()
                            onStartRecording()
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
                            onAddReminder()
                            dismiss()
                        } label: {
                            Label("Add Apple Reminder", systemImage: "bell.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EaseTokens.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(EaseTokens.surface)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(EaseTokens.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Scheduled Meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .cancel) { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }

    private func detailRow(icon: String, iconBg: Color, iconColor: Color, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                .background(iconBg)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(EaseTokens.ink)

            Spacer()

            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(EaseTokens.inkSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

// MARK: - Schedule Meeting Sheet (Matches Meetree_IOS QuickScheduleSheetView, saves straight to Apple Calendar)
struct ScheduleMeetingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ek = EventKitService.shared

    let groups: [MeetingGroup]
    let standaloneMeetings: [Meeting]
    var defaultDate: Date = Date().addingTimeInterval(3600)

    @State private var name = ""
    @State private var agenda = ""
    @State private var venue = ""
    @State private var startDate = Date().addingTimeInterval(3600)
    @State private var durationMinutes = 45
    @State private var participants: [ParticipantContact] = []
    @State private var showParticipantsSheet = false
    @State private var newName = ""
    @State private var newEmail = ""
    @State private var newPhone = ""
    @State private var selectedGroupId = ""
    @State private var reminderMinutes = 15
    @State private var alsoCreateReminder = true
    @State private var isRecurring = false
    @State private var repeatFrequency: EventRecurrenceFrequency = .weekly
    @State private var repeatCount: Int = 4
    @State private var errorMessage: String?
    @State private var isSaving = false

    private var selectedGroupName: String {
        if selectedGroupId.isEmpty { return "None" }
        return groups.first(where: { $0.id == selectedGroupId })?.name ?? "None"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(EaseTokens.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(EaseTokens.redSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        // Title & Agenda Card
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Meeting Title")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.6)
                                    .textCase(.uppercase)
                                    .foregroundStyle(EaseTokens.inkSecondary)

                                TextField("e.g. Q4 Product Roadmap Review", text: $name)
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
                                }

                                TextField("Add talking points, decisions, or goals…", text: $agenda, axis: .vertical)
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.ink)
                                    .lineLimit(2...4)
                                    .padding(12)
                                    .background(EaseTokens.surfaceSubtle)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EaseTokens.border, lineWidth: 0.75))
                            }
                        }
                        .padding(16)
                        .easeCard(cornerRadius: 22)

                        // Date & Time Tiles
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

                                DatePicker("Date", selection: $startDate, displayedComponents: .date)
                                    .labelsHidden()
                                    .tint(EaseTokens.coralDeep)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(EaseTokens.surfaceSubtle)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EaseTokens.border, lineWidth: 0.75))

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

                                DatePicker("Time", selection: $startDate, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .tint(EaseTokens.coralDeep)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(EaseTokens.surfaceSubtle)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EaseTokens.border, lineWidth: 0.75))
                        }
                        .padding(12)
                        .easeCard(cornerRadius: 22)

                        // Details Card (Venue, Participants, Link to, Recurring, Duration & Reminder)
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
                                            ForEach(["Conference Room", "Google Meet", "Zoom"], id: \.self) { option in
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
                                                        .overlay(Capsule().stroke(EaseTokens.border, lineWidth: 0.75))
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

                            HStack(spacing: 12) {
                                Image(systemName: "repeat")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(EaseTokens.lilacDeep)
                                    .frame(width: 28, height: 28)
                                    .background(EaseTokens.lilacSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                Toggle(isOn: $isRecurring.animation(.spring(response: 0.34, dampingFraction: 0.82))) {
                                    Text("Recurring")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)
                                }
                                .tint(EaseTokens.coral)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            if isRecurring {
                                Divider().padding(.leading, 54)

                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(EaseTokens.coralDeep)
                                        .frame(width: 28, height: 28)
                                        .background(EaseTokens.coralSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Text("Repeat")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)

                                    Spacer()

                                    Menu {
                                        ForEach(EventRecurrenceFrequency.allCases) { freq in
                                            Button {
                                                repeatFrequency = freq
                                            } label: {
                                                if repeatFrequency == freq {
                                                    Label(freq.rawValue, systemImage: "checkmark")
                                                } else {
                                                    Text(freq.rawValue)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(repeatFrequency.rawValue)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(EaseTokens.inkSecondary)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(EaseTokens.inkTertiary)
                                        }
                                    }

                                    Menu {
                                        ForEach(2...12, id: \.self) { count in
                                            Button {
                                                repeatCount = count
                                            } label: {
                                                if repeatCount == count {
                                                    Label("\(count) times", systemImage: "checkmark")
                                                } else {
                                                    Text("\(count) times")
                                                }
                                            }
                                        }
                                    } label: {
                                        Text("\(repeatCount)×")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(EaseTokens.coralDeep)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(EaseTokens.coralSoft)
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                            }

                            Divider().padding(.leading, 54)

                            Button {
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

                                    Text(participants.isEmpty ? "Add" : "\(participants.count) added")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.inkSecondary)

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EaseTokens.inkTertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                            }
                            .buttonStyle(.plain)

                            if !groups.isEmpty {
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
                                        Button("None") { selectedGroupId = "" }
                                        ForEach(groups) { g in
                                            Button(g.name) { selectedGroupId = g.id }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(selectedGroupName)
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

                            Divider().padding(.leading, 54)

                            HStack(spacing: 12) {
                                Image(systemName: "timer")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                                    .frame(width: 28, height: 28)
                                    .background(EaseTokens.coralSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                Text("Duration")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(EaseTokens.ink)

                                Spacer()

                                Picker("Duration", selection: $durationMinutes) {
                                    Text("30 min").tag(30)
                                    Text("45 min").tag(45)
                                    Text("60 min").tag(60)
                                    Text("90 min").tag(90)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .tint(EaseTokens.inkSecondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)

                            Divider().padding(.leading, 54)

                            Toggle(isOn: $alsoCreateReminder) {
                                HStack(spacing: 12) {
                                    Image(systemName: "bell.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(EaseTokens.green)
                                        .frame(width: 28, height: 28)
                                        .background(EaseTokens.greenSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Text("Apple Reminder (15m before)")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(EaseTokens.ink)
                                }
                            }
                            .tint(EaseTokens.green)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .easeCard(cornerRadius: 22)

                        Button {
                            saveEvent()
                        } label: {
                            Label(isSaving ? "Saving to Calendar…" : "Plan a Meeting", systemImage: "calendar.badge.plus")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(EaseTokens.coralBentoGradient)
                                .clipShape(Capsule())
                                .shadow(color: Color(hex: 0xFF622B, alpha: 0.24), radius: 10, x: 0, y: 4)
                        }
                        .buttonStyle(.plain)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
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
                    Button(role: .cancel) { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            .onAppear {
                let cal = Calendar.current
                if !cal.isDateInToday(defaultDate) {
                    startDate = cal.date(bySettingHour: 10, minute: 0, second: 0, of: defaultDate) ?? defaultDate
                }
            }
            .sheet(isPresented: $showParticipantsSheet) {
                NavigationStack {
                    Form {
                        if !participants.isEmpty {
                            Section("Added (\(participants.count))") {
                                ForEach(participants) { p in
                                    Text(p.name).font(.body.weight(.medium))
                                }
                                .onDelete { participants.remove(atOffsets: $0) }
                            }
                        }

                        Section("Add Participant") {
                            TextField("Name", text: $newName)
                            TextField("Email (optional)", text: $newEmail)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                            TextField("Phone (optional)", text: $newPhone)
                                .keyboardType(.phonePad)
                            Button("Add Participant") {
                                let clean = newName.trimmingCharacters(in: .whitespaces)
                                guard !clean.isEmpty else { return }
                                participants.append(ParticipantContact(name: clean, phone: newPhone, email: newEmail))
                                newName = ""; newEmail = ""; newPhone = ""
                            }
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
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
                .presentationDetents([.medium, .large])
            }
        }
    }

    private func saveEvent() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                let cleanTitle = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanVenue = venue.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanAgenda = agenda.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await ek.createScheduledMeeting(
                    title: cleanTitle,
                    startDate: startDate,
                    durationMinutes: durationMinutes,
                    participants: participants,
                    groupId: selectedGroupId.isEmpty ? nil : selectedGroupId,
                    standaloneMeetingId: nil,
                    reminderMinutesBefore: reminderMinutes,
                    agenda: cleanAgenda,
                    venue: cleanVenue,
                    recurrence: isRecurring ? repeatFrequency : nil,
                    repeatCount: repeatCount
                )
                if alsoCreateReminder {
                    let due = reminderMinutes > 0
                        ? startDate.addingTimeInterval(-TimeInterval(reminderMinutes * 60))
                        : startDate
                    try? await ek.createQuickReminder(
                        title: cleanTitle,
                        notes: "Scheduled in Meetree",
                        dueDate: due
                    )
                }
                EaseHaptics.done()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

private struct CalendarMeetingCardView: View {
    let event: EKEvent
    let groupName: String?
    let participants: [String]
    let agendaPoints: [String]
    let venue: String
    let recurrence: EventRecurrenceFrequency?
    let isCompleted: Bool
    let hasMoM: Bool
    var onTap: () -> Void
    var onReschedule: () -> Void
    var onDelete: () -> Void

    @State private var isExpanded = false

    private var durationMinutes: Int {
        max(15, Int(event.endDate.timeIntervalSince(event.startDate) / 60))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: 16)
                .frame(width: 110, height: 110)
                .offset(x: 34, y: -34)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 8) {
                    if let groupName {
                        Label(groupName, systemImage: "folder.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    } else {
                        Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) · \(durationMinutes)m")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.84))
                    }

                    if let recurrence {
                        Label(recurrence.rawValue, systemImage: "repeat")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color(hex: 0xF3E2FF))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(hex: 0x9A55CF).opacity(0.32))
                            .clipShape(Capsule())
                    }

                    Spacer()

                    if isCompleted {
                        Label("Completed", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(EaseTokens.greenSoft)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(EaseTokens.green.opacity(0.32))
                            .clipShape(Capsule())
                    } else {
                        Text(event.startDate.formatted(date: .omitted, time: .shortened))
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(EaseTokens.coral.opacity(0.35))
                            .clipShape(Capsule())
                    }
                }

                Text(event.title ?? "Scheduled Meeting")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if !venue.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.75))
                        Text(venue)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }

                HStack {
                    if !participants.isEmpty {
                        AvatarStack(participants: participants, borderColor: Color(hex: 0x450C26))
                        Text("\(participants.count) \(participants.count == 1 ? "member" : "members")")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.76))
                    } else {
                        Text(hasMoM ? "Tap to open Minutes (MoM)" : "Long-press for options")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.68))
                    }

                    Spacer()

                    if hasMoM {
                        HStack(spacing: 4) {
                            Text("MoM")
                                .font(.caption2.weight(.bold))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Color.white.opacity(0.9))
                    }
                }

                if isExpanded {
                    VStack(alignment: .leading, spacing: 6) {
                        Divider()
                            .overlay(Color.white.opacity(0.18))

                        Text("Agenda")
                            .font(.caption2.weight(.bold))
                            .textCase(.uppercase)
                            .tracking(0.6)
                            .foregroundStyle(Color.white.opacity(0.68))

                        if agendaPoints.isEmpty {
                            Text("No agenda points added yet.")
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.68))
                        } else {
                            ForEach(Array(agendaPoints.enumerated()), id: \.offset) { _, point in
                                HStack(alignment: .top, spacing: 7) {
                                    Circle()
                                        .fill(EaseTokens.coral)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 5)
                                    Text(point)
                                        .font(.caption)
                                        .foregroundStyle(Color.white.opacity(0.92))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if !agendaPoints.isEmpty {
                    Button {
                        EaseHaptics.tap()
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.white.opacity(0.84))
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            Spacer()
                        }
                        .padding(.top, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Hide agenda" : "Show agenda")
                }
            }
            .padding(16)
        }
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x450C26, alpha: 0.96), location: 0.0),
                    .init(color: Color(hex: 0x5E1738, alpha: 0.84), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        )
        .shadow(color: Color(hex: 0x450C26, alpha: 0.16), radius: 14, x: 0, y: 7)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture {
            onTap()
        }
        .contextMenu {
            Button {
                onReschedule()
            } label: {
                Label("Reschedule", systemImage: "calendar.badge.clock")
            }
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

private struct RescheduleEventSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ek = EventKitService.shared

    let event: EKEvent
    let groups: [MeetingGroup]

    @State private var title: String = ""
    @State private var agenda: String = ""
    @State private var venue: String = ""
    @State private var startDate: Date = Date()
    @State private var durationMinutes: Int = 45
    @State private var selectedGroupId: String = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(EaseTokens.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(EaseTokens.redSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Meeting title", text: $title)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(EaseTokens.ink)

                            Divider()

                            TextField("Agenda (optional)", text: $agenda, axis: .vertical)
                                .font(.subheadline)
                                .foregroundStyle(EaseTokens.ink)
                                .lineLimit(2...4)
                        }
                        .padding(16)
                        .easeCard(cornerRadius: 22)

                        VStack(spacing: 0) {
                            HStack {
                                Text("Date & Time")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                DatePicker("", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                                    .labelsHidden()
                                    .tint(EaseTokens.coralDeep)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 14)

                            HStack {
                                Text("Venue")
                                    .font(.subheadline.weight(.medium))
                                TextField("Location or room (optional)", text: $venue)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)

                            Divider().padding(.leading, 14)

                            HStack {
                                Text("Duration")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Picker("Duration", selection: $durationMinutes) {
                                    Text("30 min").tag(30)
                                    Text("45 min").tag(45)
                                    Text("60 min").tag(60)
                                    Text("90 min").tag(90)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        .easeCard(cornerRadius: 22)

                        Button {
                            isSaving = true
                            errorMessage = nil
                            Task {
                                do {
                                    try await ek.updateScheduledEvent(
                                        event: event,
                                        title: title,
                                        startDate: startDate,
                                        durationMinutes: durationMinutes,
                                        agenda: agenda,
                                        venue: venue,
                                        groupId: selectedGroupId.isEmpty ? nil : selectedGroupId
                                    )
                                    EaseHaptics.done()
                                    dismiss()
                                } catch {
                                    errorMessage = error.localizedDescription
                                    isSaving = false
                                }
                            }
                        } label: {
                            Label(isSaving ? "Updating…" : "Reschedule Meeting", systemImage: "calendar.badge.clock")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(EaseTokens.coralBentoGradient)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                }
            }
            .navigationTitle("Reschedule Meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .cancel) { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            .onAppear {
                let meta = ek.metadata(for: event.eventIdentifier)
                title = event.title ?? ""
                startDate = event.startDate
                durationMinutes = meta?.durationMinutes ?? max(30, Int(event.endDate.timeIntervalSince(event.startDate) / 60))
                venue = meta?.venue ?? event.location ?? ""
                selectedGroupId = meta?.groupId ?? ""
                if let a = meta?.agenda {
                    agenda = a
                }
            }
        }
    }
}

#if DEBUG
#Preview("Calendar") {
    CalendarView()
        .modelContainer(EasePreviewData.container)
}
#endif

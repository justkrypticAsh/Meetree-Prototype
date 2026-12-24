import Combine
import EventKit
import Foundation
import UIKit

enum EventRecurrenceFrequency: String, CaseIterable, Identifiable, Codable, Hashable {
    case daily = "Daily"
    case weekly = "Weekly"
    case biweekly = "Every 2 Weeks"
    case monthly = "Monthly"

    var id: String { rawValue }
}

struct ScheduledMeetingLinkMetadata: Codable, Hashable {
    var eventIdentifier: String
    var groupId: String?
    var standaloneMeetingId: String?
    var participants: [ParticipantContact]
    var agenda: String?
    var venue: String?
    var recurrence: EventRecurrenceFrequency?
    var durationMinutes: Int?
}

@MainActor
final class EventKitService: ObservableObject {
    static let shared = EventKitService()

    private var store = EKEventStore()
    private let metadataKey = "EASE_SCHEDULED_EVENT_METADATA"

    @Published var calendarAuthStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published var remindersAuthStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .reminder)
    @Published var upcomingEvents: [EKEvent] = []
    @Published var allCalendarEvents: [EKEvent] = []
    @Published var lastError: String?
    @Published var needsCalendarSettingsRedirect = false

    private var storeObserver: NSObjectProtocol?

    private init() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshStatuses()
                if self.hasCalendarAccess {
                    self.loadEvents(daysAhead: 30)
                }
            }
        }
    }

    deinit {
        if let obs = storeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func refreshStatuses() {
        calendarAuthStatus = EKEventStore.authorizationStatus(for: .event)
        remindersAuthStatus = EKEventStore.authorizationStatus(for: .reminder)
        needsCalendarSettingsRedirect = (calendarAuthStatus == .denied || calendarAuthStatus == .restricted)
    }

    var hasCalendarAccess: Bool {
        calendarAuthStatus == .fullAccess || calendarAuthStatus == .authorized
    }

    func requestCalendarAccess() async -> Bool {
        lastError = nil
        refreshStatuses()

        if calendarAuthStatus == .denied || calendarAuthStatus == .restricted {
            needsCalendarSettingsRedirect = true
            lastError = "Calendar permission is disabled in iOS Settings. Tap Open Settings to enable it."
            return false
        }

        do {
            let granted = try await store.requestFullAccessToEvents()
            store = EKEventStore()
            refreshStatuses()
            if granted || hasCalendarAccess {
                needsCalendarSettingsRedirect = false
                loadEvents(daysAhead: 30)
                return true
            } else {
                needsCalendarSettingsRedirect = (calendarAuthStatus == .denied || calendarAuthStatus == .restricted)
                lastError = "Calendar permission was not granted."
                return false
            }
        } catch {
            lastError = error.localizedDescription
            refreshStatuses()
            return false
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func requestRemindersAccess() async -> Bool {
        lastError = nil
        do {
            let granted = try await store.requestFullAccessToReminders()
            store = EKEventStore()
            refreshStatuses()
            return granted || remindersAuthStatus == .fullAccess
        } catch {
            lastError = error.localizedDescription
            refreshStatuses()
            return false
        }
    }

    func loadEvents(from startDate: Date = Calendar.current.startOfDay(for: Date()), daysAhead: Int = 30) {
        refreshStatuses()
        guard hasCalendarAccess else {
            upcomingEvents = []
            allCalendarEvents = []
            return
        }
        let cal = Calendar.current
        let pastStart = cal.date(byAdding: .day, value: -30, to: startDate) ?? startDate.addingTimeInterval(-86400 * 30)
        let endDate = cal.date(byAdding: .day, value: max(daysAhead, 60), to: startDate) ?? startDate.addingTimeInterval(86400 * 60)
        let pred = store.predicateForEvents(withStart: pastStart, end: endDate, calendars: nil)
        let nowCutoff = Date().addingTimeInterval(-3600)
        let matched = store.events(matching: pred)
            .filter { isMeetingEvent($0) }
            .sorted { $0.startDate < $1.startDate }

        allCalendarEvents = matched
        upcomingEvents = matched.filter { $0.endDate >= nowCutoff }
    }

    /// Returns true only for real meetings (excludes holidays, birthdays, all-day spans, and non-meeting personal events).
    private func isMeetingEvent(_ event: EKEvent) -> Bool {
        if event.isAllDay { return false }
        if event.calendar.type == .birthday || event.calendar.type == .subscription { return false }

        if metadata(for: event.eventIdentifier) != nil { return true }
        if let notes = event.notes,
           notes.localizedCaseInsensitiveContains("Meetree") || notes.localizedCaseInsensitiveContains("EASE") {
            return true
        }
        if event.hasAttendees || !(event.attendees?.isEmpty ?? true) {
            return true
        }

        let haystack = [event.title, event.location, event.notes, event.url?.absoluteString]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()

        let meetingSignals = [
            "zoom.us", "meet.google", "teams.microsoft", "webex", "facetime",
            "meeting", "sync", "standup", "stand-up", "review", "call", "1:1",
            "catchup", "catch-up", "interview", "demo", "retro", "planning",
            "sprint", "scrum", "discussion", "session", "client", "kickoff",
            "briefing", "huddle", "workshop", "onboarding", "townhall", "check-in"
        ]
        return meetingSignals.contains { haystack.contains($0) }
    }

    @discardableResult
    func createScheduledMeeting(
        title: String,
        startDate: Date,
        durationMinutes: Int = 45,
        participants: [ParticipantContact],
        groupId: String?,
        standaloneMeetingId: String?,
        reminderMinutesBefore: Int?,
        agenda: String? = nil,
        venue: String? = nil,
        recurrence: EventRecurrenceFrequency? = nil,
        repeatCount: Int = 1
    ) async throws -> EKEvent {
        if !hasCalendarAccess {
            let granted = await requestCalendarAccess()
            if !granted {
                throw NSError(
                    domain: "EASE.EventKit",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: lastError ?? "Calendar permission is required to schedule meetings."]
                )
            }
        }

        let cleanAgenda = agenda?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanVenue = venue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let safeDuration = max(15, durationMinutes)
        let count = recurrence == nil ? 1 : max(2, min(12, repeatCount))
        let cal = Calendar.current
        var firstCreated: EKEvent?

        for idx in 0..<count {
            let occurrenceStart: Date
            if let recurrence {
                switch recurrence {
                case .daily:
                    occurrenceStart = cal.date(byAdding: .day, value: idx, to: startDate) ?? startDate
                case .weekly:
                    occurrenceStart = cal.date(byAdding: .day, value: idx * 7, to: startDate) ?? startDate
                case .biweekly:
                    occurrenceStart = cal.date(byAdding: .day, value: idx * 14, to: startDate) ?? startDate
                case .monthly:
                    occurrenceStart = cal.date(byAdding: .month, value: idx, to: startDate) ?? startDate
                }
            } else {
                occurrenceStart = startDate
            }

            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = occurrenceStart
            event.endDate = occurrenceStart.addingTimeInterval(TimeInterval(safeDuration * 60))
            event.calendar = store.defaultCalendarForNewEvents

            if !cleanVenue.isEmpty {
                event.location = cleanVenue
            }

            var noteLines: [String] = ["Scheduled via Meetree"]
            if !cleanAgenda.isEmpty {
                noteLines.append("Agenda: \(cleanAgenda)")
            }
            if !participants.isEmpty {
                let summary = participants.map { p in
                    p.email.isEmpty ? p.name : "\(p.name) (\(p.email))"
                }.joined(separator: ", ")
                noteLines.append("Participants: \(summary)")
            }
            event.notes = noteLines.joined(separator: "\n")

            if let mins = reminderMinutesBefore, mins > 0 {
                event.addAlarm(EKAlarm(relativeOffset: -TimeInterval(mins * 60)))
            }

            try store.save(event, span: .thisEvent, commit: idx == count - 1)

            if let eid = event.eventIdentifier {
                saveMetadata(
                    ScheduledMeetingLinkMetadata(
                        eventIdentifier: eid,
                        groupId: groupId,
                        standaloneMeetingId: standaloneMeetingId,
                        participants: participants,
                        agenda: cleanAgenda.isEmpty ? nil : cleanAgenda,
                        venue: cleanVenue.isEmpty ? nil : cleanVenue,
                        recurrence: recurrence,
                        durationMinutes: safeDuration
                    )
                )
            }
            if firstCreated == nil {
                firstCreated = event
            }
        }
        loadEvents(daysAhead: 60)
        return firstCreated ?? EKEvent(eventStore: store)
    }

    func updateScheduledEvent(
        event: EKEvent,
        title: String,
        startDate: Date,
        durationMinutes: Int = 45,
        agenda: String? = nil,
        venue: String? = nil,
        groupId: String? = nil,
        participants: [ParticipantContact]? = nil
    ) async throws {
        if !hasCalendarAccess {
            let granted = await requestCalendarAccess()
            if !granted {
                throw NSError(
                    domain: "EASE.EventKit",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: lastError ?? "Calendar permission is required."]
                )
            }
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAgenda = agenda?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanVenue = venue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let safeDuration = max(15, durationMinutes)

        event.title = cleanTitle.isEmpty ? event.title : cleanTitle
        event.startDate = startDate
        event.endDate = startDate.addingTimeInterval(TimeInterval(safeDuration * 60))
        event.location = cleanVenue.isEmpty ? nil : cleanVenue

        let existingMeta = metadata(for: event.eventIdentifier)
        let finalParticipants = participants ?? existingMeta?.participants ?? []

        var noteLines: [String] = ["Scheduled via Meetree"]
        if !cleanAgenda.isEmpty {
            noteLines.append("Agenda: \(cleanAgenda)")
        }
        if !finalParticipants.isEmpty {
            let summary = finalParticipants.map { p in
                p.email.isEmpty ? p.name : "\(p.name) (\(p.email))"
            }.joined(separator: ", ")
            noteLines.append("Participants: \(summary)")
        }
        event.notes = noteLines.joined(separator: "\n")

        try store.save(event, span: .thisEvent, commit: true)

        if let eid = event.eventIdentifier {
            saveMetadata(
                ScheduledMeetingLinkMetadata(
                    eventIdentifier: eid,
                    groupId: groupId ?? existingMeta?.groupId,
                    standaloneMeetingId: existingMeta?.standaloneMeetingId,
                    participants: finalParticipants,
                    agenda: cleanAgenda.isEmpty ? nil : cleanAgenda,
                    venue: cleanVenue.isEmpty ? nil : cleanVenue,
                    recurrence: existingMeta?.recurrence,
                    durationMinutes: safeDuration
                )
            )
        }
        loadEvents(daysAhead: 60)
    }

    func deleteScheduledEvent(_ event: EKEvent) async throws {
        if !hasCalendarAccess {
            let granted = await requestCalendarAccess()
            if !granted {
                throw NSError(
                    domain: "EASE.EventKit",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: lastError ?? "Calendar permission is required."]
                )
            }
        }
        let eid = event.eventIdentifier
        try store.remove(event, span: .thisEvent, commit: true)
        if let eid {
            removeMetadata(for: eid)
        }
        loadEvents(daysAhead: 60)
    }

    func exportActionItemsToReminders(items: [ActionItemRecord], meetingTitle: String) async throws -> Int {
        let granted = remindersAuthStatus == .fullAccess ? true : await requestRemindersAccess()
        guard granted else {
            throw NSError(
                domain: "EASE.EventKit",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Reminders permission is required to export action items."]
            )
        }
        guard let list = store.defaultCalendarForNewReminders() else {
            throw NSError(
                domain: "EASE.EventKit",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "No default Reminders list found on this device."]
            )
        }

        var count = 0
        for item in items where item.status == "open" {
            let reminder = EKReminder(eventStore: store)
            reminder.title = item.text
            reminder.notes = "From Meetree meeting: \(meetingTitle)\n\"\(item.evidence)\""
            reminder.calendar = list
            try store.save(reminder, commit: false)
            count += 1
        }
        try store.commit()
        return count
    }

    func createQuickReminder(title: String, notes: String? = nil, dueDate: Date? = nil) async throws {
        let granted = remindersAuthStatus == .fullAccess ? true : await requestRemindersAccess()
        guard granted else {
            throw NSError(
                domain: "EASE.EventKit",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Reminders permission is required."]
            )
        }
        guard let list = store.defaultCalendarForNewReminders() else {
            throw NSError(
                domain: "EASE.EventKit",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "No default Reminders list found on this device."]
            )
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.notes = notes
        reminder.calendar = list
        if let dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
            reminder.addAlarm(EKAlarm(absoluteDate: dueDate))
        }
        try store.save(reminder, commit: true)
    }

    func metadata(for eventIdentifier: String?) -> ScheduledMeetingLinkMetadata? {
        guard let eid = eventIdentifier else { return nil }
        return allMetadata()[eid]
    }

    private func allMetadata() -> [String: ScheduledMeetingLinkMetadata] {
        guard let data = UserDefaults.standard.data(forKey: metadataKey),
              let dict = try? JSONDecoder().decode([String: ScheduledMeetingLinkMetadata].self, from: data) else {
            return [:]
        }
        return dict
    }

    private func saveMetadata(_ item: ScheduledMeetingLinkMetadata) {
        var dict = allMetadata()
        dict[item.eventIdentifier] = item
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: metadataKey)
        }
    }

    private func removeMetadata(for eventIdentifier: String) {
        var dict = allMetadata()
        dict.removeValue(forKey: eventIdentifier)
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: metadataKey)
        }
    }
}

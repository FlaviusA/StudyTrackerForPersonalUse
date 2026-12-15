import Foundation
import EventKit

/// Writes events and tasks into Apple Reminders (default list) via EventKit.
@MainActor
final class RemindersSync {
    static let shared = RemindersSync()
    private let store = EKEventStore()

    enum SyncError: LocalizedError {
        case denied, noList
        var errorDescription: String? {
            switch self {
            case .denied:
                return "levelUpYourLife isn't allowed to use Reminders. Turn it on in System Settings → Privacy & Security → Reminders."
            case .noList:
                return "Reminders has no default list. Open the Reminders app and create a list first."
            }
        }
    }

    private func ensureAccess() async throws {
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess { return }
        guard try await store.requestFullAccessToReminders() else { throw SyncError.denied }
    }

    /// Creates the reminder, or updates it if `id` still exists. Returns the reminder's identifier.
    func upsert(id: String?, title: String, due: Date, allDay: Bool, notes: String, completed: Bool,
                recurrence: Recurrence? = nil) async throws -> String {
        try await ensureAccess()
        let reminder: EKReminder
        if let id, let existing = store.calendarItem(withIdentifier: id) as? EKReminder {
            reminder = existing
        } else {
            guard let list = store.defaultCalendarForNewReminders() else { throw SyncError.noList }
            reminder = EKReminder(eventStore: store)
            reminder.calendar = list
        }
        reminder.title = title
        reminder.notes = notes.isEmpty ? nil : notes
        let parts: Set<Calendar.Component> = allDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
        reminder.dueDateComponents = Calendar.current.dateComponents(parts, from: due)
        reminder.alarms?.forEach { reminder.removeAlarm($0) }
        if !allDay { reminder.addAlarm(EKAlarm(absoluteDate: due)) }
        reminder.recurrenceRules = recurrence.map { [Self.rule(for: $0)] }
        reminder.isCompleted = completed
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    static func rule(for r: Recurrence) -> EKRecurrenceRule {
        let end = r.until.map { EKRecurrenceEnd(end: Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: $0)!) }
        switch r.frequency {
        case .daily: return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: end)
        case .weekdays:
            let days: [EKWeekday] = [.monday, .tuesday, .wednesday, .thursday, .friday]
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days.map { EKRecurrenceDayOfWeek($0) },
                                    daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil,
                                    setPositions: nil, end: end)
        case .weekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: end)
        case .biweekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: end)
        case .monthly: return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: end)
        case .yearly: return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: end)
        }
    }

    func remove(id: String) async {
        guard (try? await ensureAccess()) != nil,
              let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        try? store.remove(reminder, commit: true)
    }
}

extension Store {
    /// Pushes a task to Reminders. With `create: false` it only updates a task that was already exported.
    @MainActor
    func syncTaskToReminders(_ id: UUID, create: Bool = false, onError: ((String) -> Void)? = nil) {
        guard let t = tasks.first(where: { $0.id == id }), create || t.reminderID != nil else { return }
        Task { @MainActor in
            do {
                let rid = try await RemindersSync.shared.upsert(id: t.reminderID, title: t.title, due: t.deadline,
                                                                allDay: false, notes: t.subject, completed: t.done)
                if let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].reminderID != rid { tasks[i].reminderID = rid }
            } catch { onError?(error.localizedDescription) }
        }
    }

    @MainActor
    func syncEventToReminders(_ id: UUID, create: Bool = false, onError: ((String) -> Void)? = nil) {
        guard let e = events.first(where: { $0.id == id }), create || e.reminderID != nil else { return }
        Task { @MainActor in
            do {
                // A repeating event's reminder starts at its next upcoming occurrence and repeats in Reminders too.
                let due = e.recurrence != nil ? (e.nextOccurrence() ?? e.start) : e.start
                let rid = try await RemindersSync.shared.upsert(id: e.reminderID, title: e.title, due: due,
                                                                allDay: e.allDay, notes: e.notes, completed: false,
                                                                recurrence: e.recurrence)
                if let i = events.firstIndex(where: { $0.id == id }), events[i].reminderID != rid { events[i].reminderID = rid }
            } catch { onError?(error.localizedDescription) }
        }
    }

    /// Ticks a task on/off. Ticking off a repeating task creates the next one (like Apple Reminders);
    /// the series moves to the new task, and it goes to Reminders if the finished one was there.
    @MainActor
    func setTask(_ id: UUID, done: Bool, onError: ((String) -> Void)? = nil) {
        guard let i0 = tasks.firstIndex(where: { $0.id == id }) else { return }
        if done && tasks[i0].startedAt != nil { stopTask(id) }
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].done = done
        let finished = tasks[i]
        if done, let rec = finished.recurrence,
           let nextDate = rec.next(after: max(finished.deadline, Date()), timeFrom: finished.deadline,
                                   start: rec.seriesStart ?? finished.deadline) {
            var next = finished
            next.id = UUID(); next.done = false; next.deadline = nextDate; next.reminderID = nil
            next.spent = nil; next.startedAt = nil
            tasks[i].recurrence = nil
            tasks.append(next)
            if finished.reminderID != nil { syncTaskToReminders(next.id, create: true, onError: onError) }
        }
        syncTaskToReminders(id, onError: onError)
    }

    /// Saves an edited task's title, subject and deadline. A repeating task's series restarts from the new
    /// deadline; its reminder, a linked calendar event and a running time-box alert are updated too.
    @MainActor
    func updateTask(_ id: UUID, title: String, subject: String, deadline: Date, onError: ((String) -> Void)? = nil) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        let old = tasks[i]
        var t = old
        t.title = title
        t.subject = subject
        t.deadline = deadline
        let cal = Calendar.current
        let moved = old.deadline != deadline
        // Only a new day restarts the series; a new time keeps rules like "the 31st of every month" intact
        // (the next one takes its time of day from the deadline anyway).
        if t.recurrence != nil, !cal.isDate(old.deadline, inSameDayAs: deadline) {
            t.recurrence?.seriesStart = deadline
            // An end date before the new deadline would end the series right away.
            if let until = t.recurrence?.until, cal.startOfDay(for: until) < cal.startOfDay(for: deadline) {
                t.recurrence?.until = deadline
            }
        }
        guard t != old else { return }
        tasks[i] = t

        // Keep an event created together with this task in step (the calendar does the same the other way).
        if !t.done, let ei = events.firstIndex(where: { $0.taskID == id }) {
            var e = events[ei]
            e.title = title
            if moved {
                let length = e.end.map { $0.timeIntervalSince(e.start) }
                e.start = e.allDay ? cal.startOfDay(for: deadline) : deadline
                if let length { e.end = e.start.addingTimeInterval(length) }
                if e.recurrence != nil, !cal.isDate(events[ei].start, inSameDayAs: e.start) {
                    e.recurrence?.seriesStart = e.start
                    if let until = e.recurrence?.until, cal.startOfDay(for: until) < cal.startOfDay(for: e.start) {
                        e.recurrence?.until = e.start
                    }
                }
            }
            if e != events[ei] {
                events[ei] = e
                syncEventToReminders(e.id, onError: onError)
            }
        }

        syncTaskToReminders(id, onError: onError)
        // The time-box alert carries the title, so reschedule it while the timer runs.
        if t.startedAt != nil, old.title != title { setEstimate(id, t.estimate) }
    }

    @MainActor
    func removeReminder(_ reminderID: String?) {
        guard let reminderID else { return }
        Task { @MainActor in await RemindersSync.shared.remove(id: reminderID) }
    }
}

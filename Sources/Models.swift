import Foundation

private enum DurKeys: String, CodingKey {
    case id, date, subject, seconds, minutes, notes, app, note, syncKey
}

struct StudySession: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date
    var subject: String
    var seconds: Int
    var notes: String = ""

    init(id: UUID = UUID(), date: Date, subject: String, seconds: Int, notes: String = "") {
        self.id = id; self.date = date; self.subject = subject; self.seconds = seconds; self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DurKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        subject = try c.decode(String.self, forKey: .subject)
        // older saves stored whole minutes
        seconds = try c.decodeIfPresent(Int.self, forKey: .seconds) ?? (try c.decode(Int.self, forKey: .minutes) * 60)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DurKeys.self)
        try c.encode(id, forKey: .id); try c.encode(date, forKey: .date)
        try c.encode(subject, forKey: .subject); try c.encode(seconds, forKey: .seconds)
        try c.encode(notes, forKey: .notes)
    }
}

struct WasteEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date
    var app: String
    var seconds: Int
    var note: String = ""
    var syncKey: String? = nil     // set for entries imported from Screen Time

    init(id: UUID = UUID(), date: Date, app: String, seconds: Int, note: String = "", syncKey: String? = nil) {
        self.id = id; self.date = date; self.app = app; self.seconds = seconds; self.note = note; self.syncKey = syncKey
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DurKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        app = try c.decode(String.self, forKey: .app)
        seconds = try c.decodeIfPresent(Int.self, forKey: .seconds) ?? (try c.decode(Int.self, forKey: .minutes) * 60)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        syncKey = try c.decodeIfPresent(String.self, forKey: .syncKey)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DurKeys.self)
        try c.encode(id, forKey: .id); try c.encode(date, forKey: .date)
        try c.encode(app, forKey: .app); try c.encode(seconds, forKey: .seconds)
        try c.encode(note, forKey: .note)
        try c.encodeIfPresent(syncKey, forKey: .syncKey)
    }
}

struct Course: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var required: Int          // minimum attendances needed
    var checks: [Bool]         // one checkbox per class

    var attended: Int { checks.filter { $0 }.count }
    var reached: Bool { attended >= required }
}

struct TaskItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var subject: String = ""
    var deadline: Date
    var done: Bool = false
    var reminderID: String? = nil      // Apple Reminders item, once exported
    var recurrence: Recurrence? = nil  // when ticked off, the next one is created
}

struct CalendarEvent: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var start: Date
    var end: Date? = nil
    var allDay: Bool = false
    var notes: String = ""
    var reminderID: String? = nil      // Apple Reminders item, once exported
    var taskID: UUID? = nil            // task created together with this event
    var recurrence: Recurrence? = nil
    var skipped: [String]? = nil       // day keys of deleted single occurrences
    var importKey: String? = nil       // set for events imported from Apple/Google Calendar (used to update on re-import)
    var source: String? = nil          // e.g. "Apple Calendar · Work"
}

/// "1h 5m 30s", skipping zero parts.
func formatDuration(_ total: Int) -> String {
    let t = max(total, 0)
    let h = t / 3600, m = (t % 3600) / 60, s = t % 60
    var parts: [String] = []
    if h > 0 { parts.append("\(h)h") }
    if m > 0 { parts.append("\(m)m") }
    if s > 0 || parts.isEmpty { parts.append("\(s)s") }
    return parts.joined(separator: " ")
}

extension Date {
    var startOfMonth: Date {
        let c = Calendar.current
        return c.date(from: c.dateComponents([.year, .month], from: self))!
    }
}

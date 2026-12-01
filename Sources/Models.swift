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
    var checks: [Bool]         // one box per class: true = attended
    var missed: [Int]? = nil   // indexes of classes marked as missed (the rest of the unticked ones haven't happened yet)

    enum ClassState { case upcoming, attended, missed }

    func state(_ i: Int) -> ClassState {
        if checks[i] { return .attended }
        return (missed ?? []).contains(i) ? .missed : .upcoming
    }

    /// Click cycles: not yet → attended → missed → not yet.
    mutating func cycle(_ i: Int) {
        var m = Set(missed ?? [])
        switch state(i) {
        case .upcoming: checks[i] = true; m.remove(i)
        case .attended: checks[i] = false; m.insert(i)
        case .missed: m.remove(i)
        }
        missed = m.isEmpty ? nil : m.sorted()
    }

    mutating func removeLastClass() {
        guard !checks.isEmpty else { return }
        checks.removeLast()
        missed = missed?.filter { $0 < checks.count }
        if missed?.isEmpty == true { missed = nil }
    }

    var attended: Int { checks.filter { $0 }.count }
    var missedCount: Int { (missed ?? []).filter { $0 < checks.count && !checks[$0] }.count }
    var upcoming: Int { checks.count - attended - missedCount }
    var needed: Int { max(required - attended, 0) }
    var reached: Bool { attended >= required }

    enum Outlook: Equatable {
        case reached                  // minimum already met
        case comfortable(canMiss: Int)
        case lastMiss                 // exactly one more class can be missed
        case mustAttendAll(left: Int) // every remaining class is needed
        case impossible(short: Int)   // even attending everything isn't enough
    }

    var outlook: Outlook {
        if reached { return .reached }
        let canMiss = upcoming - needed
        if canMiss < 0 { return .impossible(short: -canMiss) }
        if canMiss == 0 { return .mustAttendAll(left: upcoming) }
        if canMiss == 1 { return .lastMiss }
        return .comfortable(canMiss: canMiss)
    }
}

extension Course.Outlook {
    var text: String {
        switch self {
        case .reached: return "Minimum attendance reached!"
        case .comfortable(let n): return "On track: you can still miss \(n) classes."
        case .lastMiss: return "Careful: you can miss only 1 more class."
        case .mustAttendAll(let n): return "You can't miss any more classes – attend all \(n) remaining."
        case .impossible(let n): return "The minimum can't be reached anymore: even attending every remaining class leaves you \(n) short."
        }
    }
    var icon: String {
        switch self {
        case .reached: return "checkmark.seal.fill"
        case .comfortable: return "hand.thumbsup.fill"
        case .lastMiss: return "exclamationmark.triangle.fill"
        case .mustAttendAll: return "exclamationmark.octagon.fill"
        case .impossible: return "xmark.octagon.fill"
        }
    }
    /// Red for "no more misses" and "impossible", orange for the last miss.
    var severity: Int {
        switch self {
        case .reached, .comfortable: return 0
        case .lastMiss: return 1
        case .mustAttendAll, .impossible: return 2
        }
    }
}

struct TaskItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var subject: String = ""
    var deadline: Date
    var done: Bool = false
    var reminderID: String? = nil      // Apple Reminders item, once exported
    var recurrence: Recurrence? = nil  // when ticked off, the next one is created
    var estimate: Int? = nil           // time box in seconds
    var spent: Int? = nil              // seconds worked so far (finished work sessions)
    var startedAt: Date? = nil         // set while the timer is running

    /// Time worked including a running session.
    func spentNow(at now: Date = Date()) -> Int {
        (spent ?? 0) + (startedAt.map { max(Int(now.timeIntervalSince($0)), 0) } ?? 0)
    }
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

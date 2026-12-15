import Foundation

final class Store: ObservableObject {
    @Published var sessions: [StudySession] = [] { didSet { save() } }
    @Published var courses: [Course] = [] { didSet { save() } }
    @Published var tasks: [TaskItem] = [] { didSet { save() } }
    @Published var waste: [WasteEntry] = [] { didSet { save() } }
    @Published var activities: [Activity] = [] { didSet { save() } }
    @Published var events: [CalendarEvent] = [] { didSet { save() } }
    @Published var goals: [Goal] = [] { didSet { save() } }
    @Published var longGoals: [LongGoal] = [] { didSet { save() } }         // custom long-term goals
    @Published var habits: [Habit] = [] { didSet { save() } }
    @Published var grades: [GradeItem] = [] { didSet { save() } }
    @Published var templates: [WorkoutTemplate] = [] { didSet { save() } }
    @Published var exams: [Exam] = [] { didSet { save() } }
    @Published var weekNotes: [String: String] = [:] { didSet { save() } }   // week-start day key → reflection
    @Published var importedInbox: [String] = [] { didSet { save() } }        // ids of iPhone entries already imported
    @Published var ignoredImports: [String] = [] { didSet { save() } }       // calendar imports the user deleted
    @Published var bankedXP: [BankedXP] = [] { didSet { save() } }           // XP kept from deleted finished tasks
    @Published var expenses: [Expense] = [] { didSet { save() } }            // money spent (lei)

    /// Short message shown at the top of the window (e.g. a new personal record). Not saved.
    @Published var banner: String?
    /// Set when total XP goes up, for the "+N XP" toast. Not saved.
    @Published var xpGain: XPGain?
    private var lastXP: Double?
    /// All-time XP, counted once per save so views (the sidebar level badge) don't recount all the data on every redraw.
    @Published private(set) var totalXP: Double = 0

    /// Called after every save, so notifications can react to new data.
    var onChange: (() -> Void)?
    private var loading = false

    /// Everything the app stores. Every field is optional so older files and backups still load.
    struct Payload: Codable {
        var sessions: [StudySession]?
        var courses: [Course]?
        var tasks: [TaskItem]?
        var waste: [WasteEntry]?
        var activities: [Activity]?
        var events: [CalendarEvent]?
        var goals: [Goal]?
        var longGoals: [LongGoal]?
        var habits: [Habit]?
        var grades: [GradeItem]?
        var templates: [WorkoutTemplate]?
        var exams: [Exam]?
        var weekNotes: [String: String]?
        var importedInbox: [String]?
        var ignoredImports: [String]?
        var bankedXP: [BankedXP]?
        var expenses: [Expense]?
    }

    static let folder: URL = {
        // Folder name kept from the original "Study Tracker" app so existing data still loads.
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyTracker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private let url = Store.folder.appendingPathComponent("data.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let p = try? JSONDecoder().decode(Payload.self, from: data) {
            apply(p)
        }
        lastXP = xp().total
        totalXP = lastXP ?? 0
    }

    private func apply(_ p: Payload) {
        loading = true
        defer { loading = false }
        sessions = p.sessions ?? []
        courses = p.courses ?? []
        tasks = p.tasks ?? []
        waste = p.waste ?? []
        activities = p.activities ?? []
        events = p.events ?? []
        goals = p.goals ?? []
        longGoals = p.longGoals ?? []
        habits = p.habits ?? []
        grades = p.grades ?? []
        templates = p.templates ?? []
        exams = p.exams ?? []
        weekNotes = p.weekNotes ?? [:]
        importedInbox = p.importedInbox ?? []
        ignoredImports = p.ignoredImports ?? []
        bankedXP = p.bankedXP ?? []
        expenses = p.expenses ?? []
        lastXP = nil      // loaded data isn't a "gain"
    }

    private var payload: Payload {
        Payload(sessions: sessions, courses: courses, tasks: tasks, waste: waste, activities: activities,
                events: events, goals: goals, longGoals: longGoals, habits: habits, grades: grades, templates: templates,
                exams: exams, weekNotes: weekNotes, importedInbox: importedInbox,
                ignoredImports: ignoredImports, bankedXP: bankedXP, expenses: expenses)
    }

    private func encoded() -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(payload)
    }

    private func save() {
        guard !loading, let data = encoded() else { return }
        try? data.write(to: url, options: .atomic)
        trackXP()
        onChange?()
    }

    /// Announces XP gains of at least half a point (rounded in the toast).
    private func trackXP() {
        let now = xp().total
        if let last = lastXP, now - last >= 0.5 { xpGain = XPGain(amount: now - last) }
        lastXP = now
        if totalXP != now { totalXP = now }
    }

    /// Several changes saved once (no in-between saves or XP toasts).
    private func batch(_ changes: () -> Void) {
        loading = true
        changes()
        loading = false
        save()
    }

    /// Deletes a task. A finished task's 5 XP is kept, so cleaning up the list doesn't lower your XP.
    func deleteTask(_ id: UUID) {
        guard let t = tasks.first(where: { $0.id == id }) else { return }
        batch {
            if t.done { bankedXP.append(BankedXP(date: t.deadline, amount: 5, reason: "Task: \(t.title)")) }
            tasks.removeAll { $0.id == id }
            // Events made together with the task would otherwise still say they're linked to it.
            for j in events.indices where events[j].taskID == id { events[j].taskID = nil }
        }
    }

    // MARK: backup

    func backupData() -> Data? { encoded() }

    /// Replaces all data with a backup. The current data is first copied to "data-before-restore-….json".
    func restore(from data: Data) throws {
        let p = try JSONDecoder().decode(Payload.self, from: data)
        if let current = encoded() {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try? current.write(to: Store.folder.appendingPathComponent("data-before-restore-\(stamp).json"))
        }
        apply(p)
        save()
    }

    /// Replaces everything with another copy of the data (used by the iPhone app to load the Mac's copy). No safety copy.
    func replaceAll(with data: Data) throws {
        apply(try JSONDecoder().decode(Payload.self, from: data))
        save()
    }

    // MARK: helpers

    /// Insert or refresh imported entries (one per app per day, matched by key).
    func upsertSynced(_ items: [(key: String, app: String, start: Date, seconds: Int)]) -> (added: Int, updated: Int) {
        var added = 0, updated = 0
        var list = waste
        for item in items {
            if let i = list.firstIndex(where: { $0.syncKey == item.key }) {
                if list[i].seconds != item.seconds || list[i].date != item.start {
                    list[i].seconds = item.seconds; list[i].date = item.start; updated += 1
                }
            } else {
                list.append(WasteEntry(date: item.start, app: item.app, seconds: item.seconds,
                                       note: "From Screen Time screenshot", syncKey: item.key))
                added += 1
            }
        }
        if added + updated > 0 { waste = list }
        return (added, updated)
    }

    /// Adds activities and announces any personal record they beat.
    func logActivities(_ new: [Activity]) {
        let before = Dictionary(uniqueKeysWithValues: personalRecords().map { ($0.id, $0) })
        activities.append(contentsOf: new)
        let beaten = personalRecords().filter { rec in
            guard let old = before[rec.id] else { return false }   // first-ever entries aren't "records"
            // A day that already held the daily record isn't re-announced for every extra set.
            if rec.id.hasSuffix(".day"), Calendar.current.isDate(old.date, inSameDayAs: rec.date) { return false }
            return rec.higherIsBetter ? rec.value > old.value : rec.value < old.value
        }
        if !beaten.isEmpty {
            banner = "🏆 New personal record: " + beaten.map { "\($0.title) – \($0.display)" }.joined(separator: ", ")
        }
    }

    var knownSports: [String] {
        Array(Set(activities.compactMap { $0.kind == .sport ? $0.sport : nil }.filter { !$0.isEmpty })).sorted()
    }

    var knownSubjects: [String] {
        Array(Set(sessions.map(\.subject) + courses.map(\.name) + grades.map(\.subject) + exams.map(\.subject))).sorted()
    }
}

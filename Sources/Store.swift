import Foundation

final class Store: ObservableObject {
    @Published var sessions: [StudySession] = [] { didSet { save() } }
    @Published var courses: [Course] = [] { didSet { save() } }
    @Published var tasks: [TaskItem] = [] { didSet { save() } }
    @Published var waste: [WasteEntry] = [] { didSet { save() } }

    private struct Payload: Codable {
        var sessions: [StudySession]
        var courses: [Course]
        var tasks: [TaskItem]?
        var waste: [WasteEntry]?
    }

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyTracker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("data.json")
    }()

    init() {
        if let data = try? Data(contentsOf: url),
           let p = try? JSONDecoder().decode(Payload.self, from: data) {
            sessions = p.sessions
            courses = p.courses
            tasks = p.tasks ?? []
            waste = p.waste ?? []
        }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = .prettyPrinted
        if let data = try? enc.encode(Payload(sessions: sessions, courses: courses, tasks: tasks, waste: waste)) {
            try? data.write(to: url, options: .atomic)
        }
    }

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

    var knownSubjects: [String] {
        Array(Set(sessions.map(\.subject) + courses.map(\.name))).sorted()
    }
}

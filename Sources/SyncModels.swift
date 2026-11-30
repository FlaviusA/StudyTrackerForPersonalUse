import Foundation

/// iPhone ↔ Mac sync through a folder in iCloud Drive ("levelUpYourLife").
///  • data.json          – written only by the Mac: a full copy of the data, read by the iPhone.
///  • iphone-inbox.json  – written only by the iPhone: new entries logged on the phone, imported by the Mac.
/// One writer per file, so the two devices never overwrite each other.
enum SyncFiles {
    static let folderName = "levelUpYourLife"
    static let data = "data.json"
    static let inbox = "iphone-inbox.json"
}

/// Something logged on the iPhone, waiting to be imported by the Mac.
struct InboxEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var created = Date()
    var session: StudySession?
    var activity: Activity?
    var waste: WasteEntry?

    init(session: StudySession) { id = session.id; self.session = session }
    init(activity: Activity) { id = activity.id; self.activity = activity }
    init(waste: WasteEntry) { id = waste.id; self.waste = waste }

    var summary: String {
        if let s = session { return "Study · \(s.subject) · \(formatHM(s.seconds))" }
        if let a = activity { return "\(a.kind == .sport ? (a.sport ?? "Sport") : a.kind.title) · \(a.summary)" }
        if let w = waste { return "Wasted · \(w.app) · \(formatHM(w.seconds))" }
        return "Entry"
    }
}

extension Store {
    /// Mac: adds iPhone entries that weren't imported before. Returns how many were added.
    @discardableResult
    func importInbox(_ entries: [InboxEntry]) -> Int {
        let done = Set(importedInbox)
        let new = entries.filter { !done.contains($0.id.uuidString) }
        guard !new.isEmpty else { return 0 }
        addEntries(new)
        importedInbox += new.map(\.id.uuidString)
        return new.count
    }

    /// iPhone: shows entries that the Mac hasn't imported yet (nothing is marked as imported).
    func addPending(_ entries: [InboxEntry]) { addEntries(entries) }

    private func addEntries(_ entries: [InboxEntry]) {
        let s = Set(sessions.map(\.id)), a = Set(activities.map(\.id)), w = Set(waste.map(\.id))
        let newSessions = entries.compactMap(\.session).filter { !s.contains($0.id) }
        let newActivities = entries.compactMap(\.activity).filter { !a.contains($0.id) }
        let newWaste = entries.compactMap(\.waste).filter { !w.contains($0.id) }
        if !newSessions.isEmpty { sessions += newSessions }
        if !newActivities.isEmpty { activities += newActivities }
        if !newWaste.isEmpty { waste += newWaste }
    }
}

/// Reads/writes files through NSFileCoordinator, which is how iCloud Drive files must be accessed
/// (it also downloads a file that is only in iCloud).
enum CoordinatedFile {
    static func read(_ url: URL) throws -> Data? {
        var coordError: NSError?
        var result: Data?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            do { result = try Data(contentsOf: u) } catch { readError = error }
        }
        if let e = readError as NSError?, e.domain == NSCocoaErrorDomain, e.code == NSFileReadNoSuchFileError { return nil }
        if let coordError { throw coordError }
        if let readError { throw readError }
        return result
    }

    static func write(_ data: Data, to url: URL) throws {
        var coordError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { u in
            do { try data.write(to: u, options: .atomic) } catch { writeError = error }
        }
        if let coordError { throw coordError }
        if let writeError { throw writeError }
    }
}

import Foundation
import SwiftUI

/// iPhone side of the sync. The user links the iCloud Drive "levelUpYourLife" folder once (Files picker);
/// the app keeps access through a bookmark, reads the Mac's data.json and appends phone entries to iphone-inbox.json.
@MainActor
final class MobileSync: ObservableObject {
    let store = Store()                       // local cache of the Mac's data + entries not yet imported
    @Published var linked = false
    @Published var folderName: String?
    @Published var lastSync: Date?
    @Published var pending: [InboxEntry] = []
    @Published var status: String?
    @Published var syncing = false

    private let bookmarkKey = "icloud.folderBookmark"
    private let queue = DispatchQueue(label: "levelUpYourLife.mobile.sync")

    init() {
        linked = UserDefaults.standard.data(forKey: bookmarkKey) != nil
        folderName = UserDefaults.standard.string(forKey: "icloud.folderName")
    }

    // MARK: folder access

    func link(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
            UserDefaults.standard.set(url.lastPathComponent, forKey: "icloud.folderName")
            linked = true
            folderName = url.lastPathComponent
            if url.lastPathComponent != SyncFiles.folderName {
                status = "Linked “\(url.lastPathComponent)”. The Mac app syncs to the “\(SyncFiles.folderName)” folder – pick that one if nothing shows up."
            }
            refresh()
        } catch {
            status = "Couldn't link the folder: \(error.localizedDescription)"
        }
    }

    func unlink() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: "icloud.folderName")
        linked = false; folderName = nil; pending = []
    }

    private func folderURL() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
        return url
    }

    /// Runs `work` with access to the linked folder, off the main thread.
    private func withFolder(_ work: @escaping (URL) throws -> Void, done: @escaping (Error?) -> Void) {
        guard let folder = folderURL() else { done(nil); return }
        queue.async {
            let ok = folder.startAccessingSecurityScopedResource()
            defer { if ok { folder.stopAccessingSecurityScopedResource() } }
            var failure: Error?
            do { try work(folder) } catch { failure = error }
            DispatchQueue.main.async { done(failure) }
        }
    }

    private static func readInbox(_ folder: URL) throws -> [InboxEntry] {
        guard let data = try CoordinatedFile.read(folder.appendingPathComponent(SyncFiles.inbox)) else { return [] }
        return (try? JSONDecoder().decode([InboxEntry].self, from: data)) ?? []
    }

    private static func writeInbox(_ entries: [InboxEntry], _ folder: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = .prettyPrinted
        try CoordinatedFile.write(try enc.encode(entries), to: folder.appendingPathComponent(SyncFiles.inbox))
    }

    // MARK: sync

    /// Loads the Mac's data, drops inbox entries the Mac has already imported, and shows the rest as pending.
    func refresh() {
        guard linked, !syncing else { return }
        syncing = true
        var macData: Data?
        var stillPending: [InboxEntry] = []
        withFolder({ folder in
            macData = try CoordinatedFile.read(folder.appendingPathComponent(SyncFiles.data))
            let inbox = try Self.readInbox(folder)
            let imported = Set((macData.flatMap { try? JSONDecoder().decode(Store.Payload.self, from: $0) }?.importedInbox) ?? [])
            stillPending = inbox.filter { !imported.contains($0.id.uuidString) }
            if stillPending.count != inbox.count { try Self.writeInbox(stillPending, folder) }
        }, done: { [weak self] error in
            guard let self else { return }
            self.syncing = false
            if let error { self.status = "Sync failed: \(error.localizedDescription)"; return }
            if let macData {
                do {
                    try self.store.replaceAll(with: macData)
                    self.status = nil
                } catch {
                    self.status = "The Mac's data file couldn't be read. Is iCloud sync turned on in the Mac app (Settings → iPhone)?"
                }
            } else {
                self.status = "No data from the Mac yet. In the Mac app, tick Settings → iPhone → “Sync with the iPhone app”."
            }
            self.store.addPending(stillPending)
            self.pending = stillPending
            self.lastSync = Date()
        })
    }

    /// Logs an entry from the phone: shown immediately, and appended to the inbox for the Mac to import.
    func log(_ entry: InboxEntry, completion: @escaping (Bool) -> Void) {
        guard linked else { status = "Link your iCloud folder first (Sync tab)."; completion(false); return }
        store.addPending([entry])
        pending.append(entry)
        withFolder({ folder in
            var inbox = try Self.readInbox(folder)
            inbox.append(entry)
            try Self.writeInbox(inbox, folder)
        }, done: { [weak self] error in
            if let error { self?.status = "Couldn't save to iCloud: \(error.localizedDescription)" }
            completion(error == nil)
        })
    }
}

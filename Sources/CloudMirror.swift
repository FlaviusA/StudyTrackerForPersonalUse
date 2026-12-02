import Foundation
import AppKit

/// Mac side of the iPhone sync. Off by default; turned on with the checkbox in Settings → iPhone.
/// When on: writes a copy of all data to iCloud Drive/levelUpYourLife/data.json after every change,
/// and imports entries logged on the iPhone from iphone-inbox.json (checked every 15 s and when the app comes to the front).
final class CloudMirror: ObservableObject {
    static let shared = CloudMirror()
    static let kEnabled = "icloud.sync"

    @Published private(set) var lastMirror: Date?
    @Published private(set) var lastImport: Date?
    @Published private(set) var lastImportCount = 0
    @Published private(set) var error: String?

    private weak var store: Store?
    private let queue = DispatchQueue(label: "levelUpYourLife.icloud")
    private var timer: Timer?
    private var pendingMirror: DispatchWorkItem?
    private var activeObserver: NSObjectProtocol?

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.kEnabled) }   // false unless the user ticks the box

    static var iCloudDrive: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    }
    var available: Bool { FileManager.default.fileExists(atPath: Self.iCloudDrive.path) }
    var folder: URL { Self.iCloudDrive.appendingPathComponent(SyncFiles.folderName, isDirectory: true) }

    func attach(_ store: Store) {
        self.store = store
        settingChanged()
    }

    /// Call when the checkbox changes: starts or stops syncing.
    func settingChanged() {
        timer?.invalidate(); timer = nil
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        activeObserver = nil
        guard enabled, available, store != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.importInbox() }
        timer?.tolerance = 5
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in self?.importInbox() }
        mirrorNow()
        importInbox()
    }

    /// Writes the data copy for the iPhone (debounced; data changes come in bursts).
    func dataChanged() {
        guard enabled else { return }
        pendingMirror?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.mirrorNow() }
        pendingMirror = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func mirrorNow() {
        guard enabled, available, let data = store?.backupData() else { return }
        let folder = self.folder
        queue.async { [weak self] in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try CoordinatedFile.write(data, to: folder.appendingPathComponent(SyncFiles.data))
                DispatchQueue.main.async { self?.lastMirror = Date(); self?.error = nil }
            } catch {
                DispatchQueue.main.async { self?.error = "Couldn't write to iCloud Drive: \(error.localizedDescription)" }
            }
        }
    }

    func importInbox() {
        guard enabled, available else { return }
        let url = folder.appendingPathComponent(SyncFiles.inbox)
        queue.async { [weak self] in
            guard let data = try? CoordinatedFile.read(url),
                  let entries = try? JSONDecoder().decode([InboxEntry].self, from: data), !entries.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, let store = self.store else { return }
                let n = store.importInbox(entries)
                if n > 0 {
                    self.lastImport = Date(); self.lastImportCount = n
                    store.banner = "📱 Imported \(n) entr\(n == 1 ? "y" : "ies") from your iPhone"
                }
            }
        }
    }
}

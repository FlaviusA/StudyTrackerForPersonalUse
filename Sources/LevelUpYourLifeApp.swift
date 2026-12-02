import SwiftUI

@main
struct LevelUpYourLifeApp: App {
    @StateObject private var store = Store()
    // Not @StateObject: that would re-run this body (and the whole window) on every timer tick.
    private let pomo = PomodoroModel.shared
    @AppStorage("menubar.show") private var showMenuBar = true

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(pomo)
                .frame(minWidth: 860, minHeight: 580)
                .onAppear {
                    pomo.store = store
                    Notifier.shared.start()
                    store.onChange = { [weak store] in
                        guard let store else { return }
                        Notifier.shared.refresh(store: store)
                        CloudMirror.shared.dataChanged()      // does nothing unless iCloud sync is ticked in Settings
                    }
                    CloudMirror.shared.attach(store)
                    Notifier.shared.refresh(store: store)
                }
        }
        .commands {
            CommandGroup(replacing: .importExport) {
                Button("Export Backup…") { Backup.export(store) }
                Button("Restore from Backup…") { Backup.restore(store) }
            }
        }

        // Only write the setting when it really changes: macOS reports the status item's visibility back on every
        // update, and writing the same value again re-renders the app, which updates the item again (endless loop).
        MenuBarExtra(isInserted: Binding(get: { showMenuBar },
                                         set: { if $0 != showMenuBar { showMenuBar = $0 } })) {
            MenuBarTimerView().environmentObject(pomo)
        } label: {
            MenuBarLabel(pomo: pomo)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environmentObject(store)
        }
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Menu-bar Pomodoro

struct MenuBarLabel: View {
    @ObservedObject var pomo: PomodoroModel
    @ObservedObject private var clock: PomodoroClock

    init(pomo: PomodoroModel) {
        self.pomo = pomo
        _clock = ObservedObject(wrappedValue: pomo.clock)
    }

    var body: some View {
        if pomo.ringing {
            Image(systemName: "bell.and.waves.left.and.right.fill")
        } else if pomo.running || clock.remaining < pomo.phaseTotal {
            Text("\(pomo.phase == .focus ? "◉" : "☕︎") \(clock.text)").monospacedDigit()
        } else {
            Image(systemName: "timer")
        }
    }
}

struct MenuBarTimerView: View {
    @EnvironmentObject var pomo: PomodoroModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(pomo.phase.rawValue).font(.headline).foregroundStyle(pomo.phase.color)
            MenuBarCountdown(clock: pomo.clock, phase: pomo.phase, total: pomo.phaseTotal)
            if pomo.logToStudy {
                Text("Logs to: \(pomo.subject.isEmpty ? "Focus session" : pomo.subject)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if pomo.ringing {
                Button { pomo.stopSound() } label: { Label("Stop alarm", systemImage: "bell.slash.fill") }
                    .buttonStyle(.borderedProminent).tint(.orange)
            }
            HStack {
                Button(pomo.running ? "Pause" : "Start") { pomo.running ? pomo.pause() : pomo.start() }
                    .buttonStyle(.borderedProminent)
                Button("Reset") { pomo.reset() }
                Button("Skip") { pomo.skip() }
            }
            if pomo.phase == .focus {
                LogSoFarButton(pomo: pomo, clock: pomo.clock)
            }
            if let msg = pomo.lastLogged {
                Text(msg).font(.caption).foregroundStyle(.green)
            }
            Divider()
            Button("Open levelUpYourLife") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 240)
    }
}

/// Time left and progress bar in the menu-bar popover; observes only the clock (see `PomodoroRing`).
private struct MenuBarCountdown: View {
    @ObservedObject var clock: PomodoroClock
    let phase: PomodoroPhase
    let total: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(clock.text).font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
            ProgressView(value: clock.progress(of: total)).tint(phase.color)
        }
    }
}

// MARK: - Backup

enum Backup {
    static func export(_ store: Store) {
        guard let data = store.backupData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "levelUpYourLife-backup-\(dayKey(Date())).json"
        panel.message = "Save a backup of all your data"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data.write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
    }

    static func restore(_ store: Store) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a levelUpYourLife backup"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let confirm = NSAlert()
        confirm.messageText = "Replace all data with this backup?"
        confirm.informativeText = "Your current data is saved first as “data-before-restore-….json” in the app's data folder, so this can be undone."
        confirm.addButton(withTitle: "Restore")
        confirm.addButton(withTitle: "Cancel")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        do {
            try store.restore(from: try Data(contentsOf: url))
        } catch {
            let a = NSAlert()
            a.messageText = "That file isn't a levelUpYourLife backup."
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }
}

// MARK: - Settings window (⌘,)

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @AppStorage("menubar.show") private var showMenuBar = true
    @AppStorage(Notifier.kPomodoro) private var notifPomodoro = true
    @AppStorage(Notifier.kNudge) private var notifNudge = true
    @AppStorage(Notifier.kNudgeMinutes) private var nudgeMinutes = 20 * 60
    @AppStorage(Notifier.kWaste) private var notifWaste = true
    @AppStorage(Notifier.kGoals) private var notifGoals = true
    @AppStorage(Notifier.kExams) private var notifExams = true
    @AppStorage(Notifier.kWeekly) private var notifWeekly = true
    @AppStorage(Notifier.kTimeBox) private var notifTimeBox = true
    @AppStorage(CloudMirror.kEnabled) private var iCloudSync = false
    @ObservedObject private var cloud = CloudMirror.shared

    private var nudgeTime: Binding<Date> {
        Binding(get: { Calendar.current.date(byAdding: .minute, value: nudgeMinutes, to: Calendar.current.startOfDay(for: Date()))! },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); nudgeMinutes = (c.hour ?? 20) * 60 + (c.minute ?? 0) })
    }

    var body: some View {
        TabView {
            Form {
                Toggle("Show Pomodoro timer in the menu bar", isOn: $showMenuBar)
                LabeledContent("XP rules") { Text(Levels.rules).font(.caption).foregroundStyle(.secondary) }
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Toggle("When a Pomodoro phase ends", isOn: $notifPomodoro)
                Toggle("Daily reminder if no study is logged", isOn: $notifNudge)
                if notifNudge {
                    DatePicker("Reminder time", selection: nudgeTime, displayedComponents: .hourAndMinute)
                }
                Toggle("At 80% and 100% of the weekly wasted-time limit", isOn: $notifWaste)
                Toggle("When a goal is reached", isOn: $notifGoals)
                Toggle("Exams: one week and one day before (9:00)", isOn: $notifExams)
                Toggle("Weekly review ready (Sundays 19:00)", isOn: $notifWeekly)
                Toggle("When a task's time box (estimate) runs out", isOn: $notifTimeBox)
                Button("Send a test notification") { Notifier.shared.sendTest() }
                Text("If nothing appears, allow levelUpYourLife in System Settings → Notifications.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("Notifications", systemImage: "bell") }
            .onChange(of: notifNudge) { Notifier.shared.refresh(store: store) }
            .onChange(of: nudgeMinutes) { Notifier.shared.refresh(store: store) }
            .onChange(of: notifExams) { Notifier.shared.refresh(store: store) }
            .onChange(of: notifWeekly) { Notifier.shared.refresh(store: store) }

            Form {
                Text("A backup is one file with all your study, sport, life, calendar and settings data.")
                    .foregroundStyle(.secondary)
                Button("Export backup…") { Backup.export(store) }
                Button("Restore from backup…") { Backup.restore(store) }
                Button("Show data folder in Finder") { NSWorkspace.shared.open(Store.folder) }
            }
            .formStyle(.grouped)
            .tabItem { Label("Backup", systemImage: "externaldrive") }

            Form {
                Toggle("Sync with the iPhone app through iCloud Drive", isOn: $iCloudSync)
                    .disabled(!cloud.available)
                if !cloud.available {
                    Text("iCloud Drive isn't turned on for this Mac (System Settings → Apple Account → iCloud → iCloud Drive).")
                        .font(.caption).foregroundStyle(.orange)
                } else if iCloudSync {
                    LabeledContent("Folder") {
                        Button("iCloud Drive/\(SyncFiles.folderName)") { NSWorkspace.shared.open(cloud.folder) }.buttonStyle(.link)
                    }
                    LabeledContent("Copy for iPhone updated") {
                        Text(cloud.lastMirror.map { $0.formatted(date: .omitted, time: .standard) } ?? "–")
                    }
                    LabeledContent("Last import from iPhone") {
                        Text(cloud.lastImport.map { "\($0.formatted(date: .abbreviated, time: .shortened)) · \(cloud.lastImportCount) entries" } ?? "–")
                    }
                    if let e = cloud.error { Text(e).font(.caption).foregroundStyle(.red) }
                    Button("Check iPhone entries now") { cloud.importInbox() }
                    Text("On the iPhone: open levelUpYourLife → Sync → Link iCloud folder, and choose iCloud Drive → \(SyncFiles.folderName).")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Off: nothing is written to iCloud Drive. Turn it on only if you use the iPhone app.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("iPhone", systemImage: "iphone") }
            .onChange(of: iCloudSync) { cloud.settingChanged() }
        }
        .frame(width: 540, height: 420)
    }
}

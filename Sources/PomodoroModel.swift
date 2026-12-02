import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum PomodoroPhase: String {
    case focus = "Focus", shortBreak = "Short break", longBreak = "Long break"
    var color: Color {
        switch self {
        case .focus: return .red
        case .shortBreak: return .green
        case .longBreak: return .blue
        }
    }
}

struct CustomSound: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var file: String
}

/// The part of the timer that changes every second, kept apart from the settings so a tick only
/// redraws the views that show the countdown (they observe this; the settings form doesn't).
final class PomodoroClock: ObservableObject {
    @Published var remaining: TimeInterval = 25 * 60

    var text: String {
        let t = Int(ceil(remaining))
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    func progress(of total: TimeInterval) -> Double { 1 - remaining / max(total, 1) }
}

final class PomodoroModel: ObservableObject {
    /// One shared instance. The App holds it as a plain `let` (not `@StateObject`), so timer ticks only
    /// redraw the views that show the timer, not the whole app.
    static let shared = PomodoroModel()

    static let systemSounds = ["Glass", "Hero", "Ping", "Sosumi", "Submarine", "Funk", "Blow", "Bottle",
                               "Frog", "Morse", "Pop", "Purr", "Tink", "Basso"]
    /// The system sounds that exist on this Mac. Looked up once: `NSSound(named:)` searches folders on disk.
    static let availableSystemSounds = systemSounds.filter { NSSound(named: $0) != nil }

    private let defaults = UserDefaults.standard
    weak var store: Store?

    @Published var phase: PomodoroPhase = .focus
    /// Time left in the current phase. Lives in `clock`: views that show it must observe `clock`.
    let clock = PomodoroClock()
    var remaining: TimeInterval {
        get { clock.remaining }
        set { clock.remaining = newValue }
    }
    @Published var running = false
    @Published var completedFocus = 0

    @Published var focusSec: Int { didSet { defaults.set(focusSec, forKey: "pomo.focusSec"); refresh() } }
    @Published var shortSec: Int { didSet { defaults.set(shortSec, forKey: "pomo.shortSec"); refresh() } }
    @Published var longSec: Int { didSet { defaults.set(longSec, forKey: "pomo.longSec"); refresh() } }
    @Published var cycles: Int { didSet { defaults.set(cycles, forKey: "pomo.cycles") } }
    @Published var autoStart: Bool { didSet { defaults.set(autoStart, forKey: "pomo.auto") } }
    @Published var logToStudy: Bool { didSet { defaults.set(logToStudy, forKey: "pomo.log") } }
    @Published var subject: String { didSet { defaults.set(subject, forKey: "pomo.subject") } }
    @Published var soundID: String { didSet { defaults.set(soundID, forKey: "pomo.sound") } }
    @Published var customSounds: [CustomSound] {
        didSet { defaults.set(try? JSONEncoder().encode(customSounds), forKey: "pomo.custom") }
    }

    private var endDate: Date?
    private var timer: Timer?
    private var player: NSSound?

    private let soundsDir: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyTracker/Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    init() {
        let d = UserDefaults.standard
        focusSec = d.object(forKey: "pomo.focusSec") as? Int ?? (d.object(forKey: "pomo.focus") as? Int ?? 25) * 60
        shortSec = d.object(forKey: "pomo.shortSec") as? Int ?? (d.object(forKey: "pomo.short") as? Int ?? 5) * 60
        longSec = d.object(forKey: "pomo.longSec") as? Int ?? (d.object(forKey: "pomo.long") as? Int ?? 15) * 60
        cycles = d.object(forKey: "pomo.cycles") as? Int ?? 4
        autoStart = d.bool(forKey: "pomo.auto")
        logToStudy = d.object(forKey: "pomo.log") as? Bool ?? true
        subject = d.string(forKey: "pomo.subject") ?? ""
        soundID = d.string(forKey: "pomo.sound") ?? "system:Glass"
        if let data = d.data(forKey: "pomo.custom"),
           let list = try? JSONDecoder().decode([CustomSound].self, from: data) {
            customSounds = list
        } else { customSounds = [] }
        remaining = TimeInterval(max(focusSec, 1))
    }

    func duration(_ p: PomodoroPhase) -> TimeInterval {
        switch p {
        case .focus: return TimeInterval(max(focusSec, 1))
        case .shortBreak: return TimeInterval(max(shortSec, 1))
        case .longBreak: return TimeInterval(max(longSec, 1))
        }
    }

    private func refresh() { if !running { remaining = duration(phase) } }

    // MARK: controls
    func start() {
        guard !running else { return }
        endDate = Date().addingTimeInterval(remaining)
        running = true
        let next: PomodoroPhase = phase == .focus
            ? ((completedFocus + 1) % max(cycles, 1) == 0 ? .longBreak : .shortBreak) : .focus
        Notifier.shared.schedulePomodoro(at: endDate!, finished: phase.rawValue, next: next.rawValue)
        // Tick once per second, just after the shown seconds change (e.g. 24:59.0 → fires at 24:58.98).
        let fraction = remaining - remaining.rounded(.down)
        let firstFire = Date().addingTimeInterval((fraction > 0 ? fraction : 1) + 0.02)
        let t = Timer(fire: firstFire, interval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1            // lets macOS group the wake-up with other work
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        guard running, let end = endDate else { return }
        remaining = max(0, end.timeIntervalSinceNow)    // keep the exact time left, not the rounded one
        stopTimer()
        Notifier.shared.cancelPomodoro()
    }

    func reset() {
        stopTimer()
        Notifier.shared.cancelPomodoro()
        remaining = duration(phase)
    }

    func skip() {
        stopTimer()
        Notifier.shared.cancelPomodoro()
        advance(logging: false)
    }

    private func stopTimer() {
        timer?.invalidate(); timer = nil
        running = false
        endDate = nil
    }

    private func tick() {
        guard let end = endDate else { return }
        let left = max(0, end.timeIntervalSinceNow)
        if left <= 0 { remaining = 0; finish(); return }
        // Every assignment to a @Published property redraws its views, so only publish when the shown second changes.
        if left.rounded(.up) != remaining.rounded(.up) { remaining = left }
    }

    private func finish() {
        stopTimer()
        playSelected()
        advance(logging: true)
        if autoStart { start() }
    }

    private func advance(logging: Bool) {
        if phase == .focus {
            if logging {
                completedFocus += 1
                if logToStudy, let store {
                    let name = subject.trimmingCharacters(in: .whitespaces)
                    store.sessions.append(StudySession(date: Date().addingTimeInterval(-TimeInterval(focusSec)),
                                                       subject: name.isEmpty ? "Focus session" : name,
                                                       seconds: focusSec, notes: "Pomodoro"))
                }
            }
            phase = logging && completedFocus % max(cycles, 1) == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        remaining = duration(phase)
    }

    // MARK: sounds
    var allSoundOptions: [(id: String, name: String)] {
        let sys = Self.availableSystemSounds.map { (id: "system:\($0)", name: $0) }
        return sys + customSounds.map { (id: "custom:\($0.id.uuidString)", name: $0.name) }
    }

    func playSelected() { play(soundID) }

    func play(_ id: String) {
        player?.stop()
        if id.hasPrefix("system:") {
            player = NSSound(named: String(id.dropFirst(7)))
        } else if id.hasPrefix("custom:"),
                  let c = customSounds.first(where: { "custom:\($0.id.uuidString)" == id }) {
            player = NSSound(contentsOf: soundsDir.appendingPathComponent(c.file), byReference: false)
        }
        player?.play()
    }

    func stopSound() { player?.stop() }

    func uploadSound() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a sound for the Pomodoro alarm"
        guard panel.runModal() == .OK, let src = panel.url else { return }
        let file = "\(UUID().uuidString)-\(src.lastPathComponent)"
        do {
            try FileManager.default.copyItem(at: src, to: soundsDir.appendingPathComponent(file))
            let c = CustomSound(name: src.deletingPathExtension().lastPathComponent, file: file)
            customSounds.append(c)
            soundID = "custom:\(c.id.uuidString)"
            play(soundID)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    func removeSelectedCustom() {
        guard soundID.hasPrefix("custom:"),
              let c = customSounds.first(where: { "custom:\($0.id.uuidString)" == soundID }) else { return }
        try? FileManager.default.removeItem(at: soundsDir.appendingPathComponent(c.file))
        customSounds.removeAll { $0.id == c.id }
        soundID = "system:Glass"
    }
}

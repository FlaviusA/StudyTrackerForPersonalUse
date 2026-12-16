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

    /// The iPhone-style ringtones and alert tones macOS keeps for FaceTime and Clock. They're longer and
    /// louder than the short system sounds. Read from the system at runtime (not bundled), so a Mac
    /// without them just shows fewer options.
    private static let toneLibrary = URL(fileURLWithPath:
        "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources", isDirectory: true)
    static let ringtones: [(id: String, name: String)] = tones(in: ["Ringtones"], prefix: "ringtone:")
    static let alertTones: [(id: String, name: String)] =
        tones(in: ["AlertTones/Modern", "AlertTones/Classic", "AlertTones/EncoreInfinitum"], prefix: "tone:")

    private static func tones(in dirs: [String], prefix: String) -> [(id: String, name: String)] {
        let fm = FileManager.default
        var out: [(id: String, name: String)] = []
        for dir in dirs {
            let files = (try? fm.contentsOfDirectory(atPath: toneLibrary.appendingPathComponent(dir).path)) ?? []
            for f in files where f.hasSuffix(".m4r") || f.hasSuffix(".caf") {
                var name = (f as NSString).deletingPathExtension
                if name.hasSuffix("-EncoreInfinitum") { name = String(name.dropLast(16)) + " (Encore)" }
                out.append((id: prefix + dir + "/" + f, name: name))
            }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// What the alarm does when a phase ends.
    enum RingMode: String, CaseIterable, Identifiable {
        case once, timed, untilStopped
        var id: String { rawValue }
        var label: String {
            switch self {
            case .once: return "Play once"
            case .timed: return "For a set time"
            case .untilStopped: return "Until I stop it"
            }
        }
    }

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
    /// Length of the current phase, fixed when it begins: changing a duration mid-session applies from
    /// the next session, so the ring and the logged time stay right.
    @Published private(set) var phaseTotal: TimeInterval = 25 * 60
    @Published var completedFocus = 0
    /// "Logged 18m 32s to Maths" after time was logged early; cleared when the timer starts again.
    @Published var lastLogged: String?

    @Published var focusSec: Int { didSet { defaults.set(focusSec, forKey: "pomo.focusSec"); refresh() } }
    @Published var shortSec: Int { didSet { defaults.set(shortSec, forKey: "pomo.shortSec"); refresh() } }
    @Published var longSec: Int { didSet { defaults.set(longSec, forKey: "pomo.longSec"); refresh() } }
    @Published var cycles: Int { didSet { defaults.set(cycles, forKey: "pomo.cycles") } }
    @Published var autoStart: Bool { didSet { defaults.set(autoStart, forKey: "pomo.auto") } }
    @Published var logToStudy: Bool { didSet { defaults.set(logToStudy, forKey: "pomo.log") } }
    @Published var subject: String { didSet { defaults.set(subject, forKey: "pomo.subject") } }
    @Published var soundID: String { didSet { defaults.set(soundID, forKey: "pomo.sound") } }
    @Published var ringMode: RingMode { didSet { defaults.set(ringMode.rawValue, forKey: "pomo.ringMode") } }
    /// How long the alarm loops in `.timed` mode.
    @Published var ringTime: Int {
        didSet {
            if ringTime < 1 { ringTime = 1; return }
            defaults.set(ringTime, forKey: "pomo.ringTime")
        }
    }
    /// True while the end-of-phase alarm (or a preview) is sounding; shows the Stop alarm button.
    @Published private(set) var ringing = false
    @Published var customSounds: [CustomSound] {
        didSet { defaults.set(try? JSONEncoder().encode(customSounds), forKey: "pomo.custom") }
    }

    private var endDate: Date?
    private var timer: Timer?
    private var player: NSSound?
    private var ringTimer: Timer?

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
        ringMode = RingMode(rawValue: d.string(forKey: "pomo.ringMode") ?? "") ?? .timed
        ringTime = max(d.object(forKey: "pomo.ringTime") as? Int ?? 60, 1)
        if let data = d.data(forKey: "pomo.custom"),
           let list = try? JSONDecoder().decode([CustomSound].self, from: data) {
            customSounds = list
        } else { customSounds = [] }
        resetPhase()
    }

    func duration(_ p: PomodoroPhase) -> TimeInterval {
        switch p {
        case .focus: return TimeInterval(max(focusSec, 1))
        case .shortBreak: return TimeInterval(max(shortSec, 1))
        case .longBreak: return TimeInterval(max(longSec, 1))
        }
    }

    /// A new duration shows straight away on an untouched timer; a started or paused session keeps its time.
    private func refresh() { if !running && remaining == phaseTotal { resetPhase() } }

    private func resetPhase() {
        phaseTotal = duration(phase)
        remaining = phaseTotal
    }

    // MARK: controls
    /// Start from the UI: also silences a ringing alarm.
    func start() {
        stopSound()
        lastLogged = nil
        begin()
    }

    private func begin() {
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
        stopSound()
        guard running, let end = endDate else { return }
        remaining = max(0, end.timeIntervalSinceNow)    // keep the exact time left, not the rounded one
        stopTimer()
        Notifier.shared.cancelPomodoro()
    }

    func reset() {
        stopSound()
        stopTimer()
        Notifier.shared.cancelPomodoro()
        resetPhase()
    }

    func skip() {
        stopSound()
        stopTimer()
        Notifier.shared.cancelPomodoro()
        advance(logging: false)
    }

    /// Focus time done so far in the current focus phase, to the second (0 during a break).
    var focusDone: Int {
        guard phase == .focus else { return 0 }
        let left = endDate.map { max(0, $0.timeIntervalSinceNow) } ?? remaining
        return max(Int(phaseTotal - left), 0)
    }

    /// Ends the focus session early and logs the time done so far to the Study Log (even with
    /// "Log finished focus sessions" off, since you asked for it). It isn't counted as a finished
    /// pomodoro; the timer goes back to a full focus session.
    func logFocusSoFar() {
        let done = focusDone
        guard done > 0 else { return }
        stopSound()
        stopTimer()
        Notifier.shared.cancelPomodoro()
        let name = logSession(seconds: done)
        lastLogged = "Logged \(formatDuration(done)) to \(name)"
        resetPhase()
    }

    /// Adds a focus session that ended now to the Study Log; returns the subject it went under.
    @discardableResult
    private func logSession(seconds: Int) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespaces)
        let name = trimmed.isEmpty ? "Focus session" : trimmed
        store?.sessions.append(StudySession(date: Date().addingTimeInterval(-TimeInterval(seconds)),
                                            subject: name, seconds: seconds, notes: "Pomodoro"))
        return name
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
        switch ringMode {
        case .once: play(soundID, ringFor: 0)
        case .timed: play(soundID, ringFor: ringTime)
        case .untilStopped: play(soundID, ringFor: -1)
        }
        advance(logging: true)
        if autoStart { begin() }    // keeps the alarm going; start() would silence it
    }

    private func advance(logging: Bool) {
        if phase == .focus {
            if logging {
                completedFocus += 1
                if logToStudy { logSession(seconds: Int(phaseTotal)) }
            }
            phase = logging && completedFocus % max(cycles, 1) == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        resetPhase()
    }

    // MARK: sounds
    var systemSoundOptions: [(id: String, name: String)] {
        Self.availableSystemSounds.map { (id: "system:\($0)", name: $0) }
    }

    var customSoundOptions: [(id: String, name: String)] {
        customSounds.map { (id: "custom:\($0.id.uuidString)", name: $0.name) }
    }

    /// Preview: plays the chosen sound once.
    func playSelected() { play(soundID, ringFor: 0) }

    /// Plays a sound. `ringFor`: 0 = once, > 0 = loop for that many seconds, -1 = loop until `stopSound()`.
    private func play(_ id: String, ringFor: Int) {
        stopSound()
        player = sound(for: id) ?? NSSound(named: "Glass")    // a vanished ringtone still rings
        guard let player else { return }
        player.loops = ringFor != 0
        player.play()
        ringing = true
        let length = ringFor == 0 ? player.duration : TimeInterval(ringFor)
        if ringFor >= 0 {
            let t = Timer(timeInterval: max(length, 0.5), repeats: false) { [weak self] _ in self?.stopSound() }
            RunLoop.main.add(t, forMode: .common)
            ringTimer = t
        }
    }

    private func sound(for id: String) -> NSSound? {
        if id.hasPrefix("system:") { return NSSound(named: String(id.dropFirst(7))) }
        for prefix in ["ringtone:", "tone:"] where id.hasPrefix(prefix) {
            let url = Self.toneLibrary.appendingPathComponent(String(id.dropFirst(prefix.count)))
            return NSSound(contentsOf: url, byReference: true)
        }
        if id.hasPrefix("custom:"), let c = customSounds.first(where: { "custom:\($0.id.uuidString)" == id }) {
            return NSSound(contentsOf: soundsDir.appendingPathComponent(c.file), byReference: false)
        }
        return nil
    }

    func stopSound() {
        ringTimer?.invalidate(); ringTimer = nil
        player?.stop(); player = nil
        if ringing { ringing = false }
    }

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
            playSelected()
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

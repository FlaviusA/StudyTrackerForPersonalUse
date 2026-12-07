import Foundation

// MARK: - Date ranges

extension DateInterval {
    /// Start included, end excluded. (`contains` includes the end, so an entry at exactly midnight
    /// would count in both the day/week that ends and the one that starts.)
    func includes(_ date: Date) -> Bool { date >= start && date < end }
}

// MARK: - Day keys ("2026-11-30")

private let dayKeyFormatter: DateFormatter = {
    let f = DateFormatter()
    f.calendar = Calendar.current
    f.dateFormat = "yyyy-MM-dd"
    return f
}()
func dayKey(_ d: Date) -> String { dayKeyFormatter.string(from: d) }
func dateFromKey(_ k: String) -> Date? { dayKeyFormatter.date(from: k) }

// MARK: - Goals

enum GoalMetric: String, Codable, CaseIterable, Identifiable {
    case studyTime, pushups, pullups, plankTime, runDistance, sportTime, workouts, habitChecks, wastedLimit
    var id: String { rawValue }

    var title: String {
        switch self {
        case .studyTime: return "Study time"
        case .pushups: return "Push-ups"
        case .pullups: return "Pull-ups"
        case .plankTime: return "Plank time"
        case .runDistance: return "Running distance"
        case .sportTime: return "Sport time"
        case .workouts: return "Activities logged"
        case .habitChecks: return "Habit check-ins"
        case .wastedLimit: return "Wasted time (stay under)"
        }
    }
    var unit: String {
        switch self {
        case .studyTime, .sportTime, .wastedLimit: return "h"
        case .pushups, .pullups: return "reps"
        case .plankTime: return "min"
        case .runDistance: return "km"
        case .workouts: return "activities"
        case .habitChecks: return "check-ins"
        }
    }
    var icon: String {
        switch self {
        case .studyTime: return "book.fill"
        case .pushups: return ActivityKind.pushups.icon
        case .pullups: return ActivityKind.pullups.icon
        case .plankTime: return ActivityKind.plank.icon
        case .runDistance: return ActivityKind.run.icon
        case .sportTime: return ActivityKind.sport.icon
        case .workouts: return "flame.fill"
        case .habitChecks: return "checkmark.circle.fill"
        case .wastedLimit: return "hourglass"
        }
    }
    /// A limit is "achieved" by staying at or below the target.
    var isLimit: Bool { self == .wastedLimit }
}

enum GoalPeriod: String, Codable, CaseIterable, Identifiable {
    case day, week, month
    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "Daily"
        case .week: return "Weekly"
        case .month: return "Monthly"
        }
    }
    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }
}

struct Goal: Identifiable, Codable, Equatable {
    var id = UUID()
    var metric: GoalMetric
    var period: GoalPeriod
    var target: Double
}

struct GoalProgress {
    let value: Double
    let target: Double
    var fraction: Double { target > 0 ? value / target : 0 }
    let isLimit: Bool
    var done: Bool { isLimit ? value <= target : value >= target }
    var over: Bool { isLimit && value > target }
}

func formatGoalNumber(_ v: Double) -> String {
    v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
}

// MARK: - Long-term goals

/// How a long-term goal measures progress.
enum LongGoalKind: String, Codable, CaseIterable, Identifiable {
    case number       // a custom number you log yourself (books read, € saved, km climbed…)
    case milestones   // a checklist of steps
    case tracked      // counted from data the app already has (study hours, km run…) since the start date
    var id: String { rawValue }
    var title: String {
        switch self {
        case .number: return "Custom number"
        case .milestones: return "Milestones"
        case .tracked: return "From app data"
        }
    }
    var hint: String {
        switch self {
        case .number: return "You log progress yourself, e.g. “Read 24 books”, “Save 5000 lei”."
        case .milestones: return "A checklist of steps, e.g. “Learn Spanish”: A1, A2, B1, exam."
        case .tracked: return "Counted automatically since the start date, e.g. “500 h of study”, “300 km run”."
        }
    }
}

struct LongGoalEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var amount: Double
    var note: String = ""

    init(id: UUID = UUID(), date: Date = Date(), amount: Double, note: String = "") {
        self.id = id; self.date = date; self.amount = amount; self.note = note
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        amount = try c.decode(Double.self, forKey: .amount)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

struct Milestone: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var doneDate: Date? = nil
    var done: Bool { doneDate != nil }
}

struct LongGoal: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var note: String = ""
    var kind: LongGoalKind = .number
    var start = Calendar.current.startOfDay(for: Date())
    var deadline: Date? = nil
    var target: Double = 10
    var unit: String = ""
    var metric: GoalMetric? = nil            // only for .tracked
    var entries: [LongGoalEntry] = []        // only for .number
    var milestones: [Milestone] = []         // only for .milestones
    var achieved: Date? = nil                // set when you mark it achieved

    init(title: String = "", kind: LongGoalKind = .number) {
        self.title = title; self.kind = kind
    }

    /// Every key but id/title/kind is optional, so files from older or newer versions still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        kind = (try? c.decode(LongGoalKind.self, forKey: .kind)) ?? .number
        start = try c.decodeIfPresent(Date.self, forKey: .start) ?? Date()
        deadline = try c.decodeIfPresent(Date.self, forKey: .deadline)
        target = try c.decodeIfPresent(Double.self, forKey: .target) ?? 1
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? ""
        metric = try? c.decodeIfPresent(GoalMetric.self, forKey: .metric)
        entries = try c.decodeIfPresent([LongGoalEntry].self, forKey: .entries) ?? []
        milestones = try c.decodeIfPresent([Milestone].self, forKey: .milestones) ?? []
        achieved = try c.decodeIfPresent(Date.self, forKey: .achieved)
    }

    var icon: String {
        switch kind {
        case .number: return "flag.checkered"
        case .milestones: return "list.bullet.clipboard"
        case .tracked: return metric?.icon ?? "chart.line.uptrend.xyaxis"
        }
    }
    var displayUnit: String {
        switch kind {
        case .number: return unit
        case .milestones: return "steps"
        case .tracked: return metric?.unit ?? ""
        }
    }
}

/// Metrics that make sense as a long-term total (a "stay under" limit doesn't).
let longGoalMetrics = GoalMetric.allCases.filter { !$0.isLimit }

struct LongGoalProgress {
    let value: Double
    let target: Double
    var fraction: Double { target > 0 ? min(value / target, 1) : 0 }
    var reached: Bool { target > 0 && value >= target }
    /// Days until the deadline (negative = past it). Nil without a deadline.
    let daysLeft: Int?
    /// Where you'd be today if progress were spread evenly from start to deadline. Nil without a deadline.
    let expected: Double?
    var onTrack: Bool { expected.map { value >= $0 } ?? true }
}

// MARK: - Habits

struct Habit: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var checks: [String] = []      // day keys of completed days
    var created = Date()

    func isChecked(_ d: Date) -> Bool { checks.contains(dayKey(d)) }

    mutating func toggle(_ d: Date) {
        let k = dayKey(d)
        if let i = checks.firstIndex(of: k) { checks.remove(at: i) } else { checks.append(k) }
    }

    /// Consecutive days up to today (or yesterday, if today isn't done yet).
    var currentStreak: Int {
        let cal = Calendar.current
        let set = Set(checks)
        var d = cal.startOfDay(for: Date())
        if !set.contains(dayKey(d)) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while set.contains(dayKey(d)) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    var bestStreak: Int {
        let cal = Calendar.current
        let days = checks.compactMap(dateFromKey).map { cal.startOfDay(for: $0) }.sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in days {
            if let p = prev, cal.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else if prev != d { run = 1 }
            best = max(best, run); prev = d
        }
        return best
    }
}

// MARK: - Grades

struct GradeItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var subject: String
    var name: String
    var score: Double
    var maxScore: Double = 10
    var weight: Double = 1
    var date = Date()

    var percent: Double { maxScore > 0 ? score / maxScore * 100 : 0 }
}

// MARK: - Workout templates

struct TemplateItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ActivityKind
    var sets: Int = 1
    var reps: Int? = nil
    var seconds: Int? = nil
    var km: Double? = nil
    var sport: String? = nil

    static func blank(_ kind: ActivityKind) -> TemplateItem {
        let a = Activity.blank(kind)
        return TemplateItem(kind: kind, sets: kind == .pushups || kind == .pullups || kind == .plank ? 3 : 1,
                            reps: a.reps, seconds: a.seconds, km: a.km, sport: a.sport)
    }

    var usesSets: Bool { kind == .pushups || kind == .pullups || kind == .plank }

    var summary: String {
        switch kind {
        case .pushups, .pullups: return "\(kind.title): \(sets)×\(reps ?? 0)"
        case .plank: return "Plank: \(sets)×\(formatDuration(seconds ?? 0))"
        case .run:
            return "Run: " + String(format: "%.1f km", km ?? 0) + ((seconds ?? 0) > 0 ? " in \(formatDuration(seconds ?? 0))" : "")
        case .sport: return "\(sport?.isEmpty == false ? sport! : "Sport"): \(formatHM(seconds ?? 0))"
        }
    }
}

struct WorkoutTemplate: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var items: [TemplateItem] = []

    /// One logged activity per exercise; sets are multiplied into the total.
    func activities(at date: Date) -> [Activity] {
        items.map { item in
            let n = item.usesSets ? max(item.sets, 1) : 1
            let detail = item.usesSets && n > 1
                ? " (\(n)×\(item.kind == .plank ? formatDuration(item.seconds ?? 0) : "\(item.reps ?? 0)"))" : ""
            return Activity(kind: item.kind, date: date,
                            reps: item.reps.map { $0 * n },
                            seconds: item.seconds.map { $0 * n },
                            km: item.km, sport: item.sport,
                            note: name + detail)
        }
    }
}

// MARK: - Personal records

struct PersonalRecord: Identifiable {
    let id: String
    let title: String
    let value: Double
    let display: String
    let date: Date
    var higherIsBetter = true
    let kind: ActivityKind
}

// MARK: - XP and levels

/// XP kept after its source was deleted (e.g. a finished task), so tidying up doesn't cost XP.
struct BankedXP: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date          // counts in the week of this date
    var amount: Double
    var reason: String
}

/// A recent XP gain, shown briefly as "+5 XP". The id makes two equal gains show twice.
struct XPGain: Equatable {
    let id = UUID()
    let amount: Double
}

struct XPBreakdown {
    var study = 0.0, sport = 0.0, attendance = 0.0, tasks = 0.0, habits = 0.0, wasted = 0.0
    var total: Double { study + sport + attendance + tasks + habits - wasted }
}

enum Levels {
    /// XP needed to reach level n (level 1 starts at 0): 0, 100, 300, 600, 1000, …
    static func threshold(_ n: Int) -> Double { 50 * Double(n) * Double(n - 1) }

    static func level(for xp: Double) -> Int {
        var n = 1
        while threshold(n + 1) <= xp { n += 1 }
        return n
    }

    static func title(_ level: Int) -> String {
        switch level {
        case ..<5: return "Beginner"
        case 5..<10: return "Apprentice"
        case 10..<15: return "Achiever"
        case 15..<20: return "Expert"
        case 20..<30: return "Master"
        default: return "Legend"
        }
    }

    static let rules = """
    Study: 10 XP per hour · Push-ups: 1 XP per 5 · Pull-ups: 1 XP per 2 · Plank: 2 XP per minute · \
    Running: 10 XP per km · Sports: 10 XP per hour · Class attended: 5 XP · Task done: 5 XP · \
    Habit check-in: 3 XP · Wasted time: −5 XP per hour
    """
}

extension Store {
    private var cal: Calendar { Calendar.current }

    func interval(_ period: GoalPeriod, containing d: Date = Date()) -> DateInterval {
        cal.dateInterval(of: period.component, for: d)!
    }

    private func habitChecks(in i: DateInterval) -> Int {
        habits.reduce(0) { sum, h in
            sum + h.checks.compactMap(dateFromKey).filter { i.includes($0) }.count
        }
    }

    /// Value of a goal metric over an interval, in the metric's unit.
    func value(_ m: GoalMetric, in i: DateInterval) -> Double {
        let acts = activities.filter { i.includes($0.date) }
        func sum(_ k: ActivityKind) -> Double { acts.filter { $0.kind == k }.map(\.metric).reduce(0, +) }
        switch m {
        case .studyTime: return Double(sessions.filter { i.includes($0.date) }.map(\.seconds).reduce(0, +)) / 3600
        case .pushups: return sum(.pushups)
        case .pullups: return sum(.pullups)
        case .plankTime: return sum(.plank) / 60
        case .runDistance: return sum(.run)
        case .sportTime: return sum(.sport) / 3600
        case .workouts: return Double(acts.count)
        case .habitChecks: return Double(habitChecks(in: i))
        case .wastedLimit: return Double(waste.filter { i.includes($0.date) }.map(\.seconds).reduce(0, +)) / 3600
        }
    }

    func progress(_ g: Goal, at d: Date = Date()) -> GoalProgress {
        GoalProgress(value: value(g.metric, in: interval(g.period, containing: d)), target: g.target, isLimit: g.metric.isLimit)
    }

    func progress(_ g: LongGoal, now: Date = Date()) -> LongGoalProgress {
        let start = cal.startOfDay(for: g.start)
        let value: Double, target: Double
        switch g.kind {
        case .number:
            value = g.entries.map(\.amount).reduce(0, +); target = g.target
        case .milestones:
            value = Double(g.milestones.filter(\.done).count); target = Double(g.milestones.count)
        case .tracked:
            // Counts from the start date up to now (or the end of the deadline day, if that has passed).
            let deadlineEnd = g.deadline.map { cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: $0))! }
            let end = max(start, min(now, deadlineEnd ?? now))
            value = g.metric.map { self.value($0, in: DateInterval(start: start, end: end)) } ?? 0
            target = g.target
        }
        var daysLeft: Int?, expected: Double?
        if let dl = g.deadline {
            let due = cal.startOfDay(for: dl), today = cal.startOfDay(for: now)
            daysLeft = cal.dateComponents([.day], from: today, to: due).day
            let total = due.timeIntervalSince(start)
            if total > 0 {
                expected = target * min(max(now.timeIntervalSince(start) / total, 0), 1)
            }
        }
        return LongGoalProgress(value: value, target: target, daysLeft: daysLeft, expected: expected)
    }

    /// XP earned inside an interval (nil = all time). Attendance has no dates, so it only counts all-time.
    func xp(in i: DateInterval? = nil) -> XPBreakdown {
        func inside(_ d: Date) -> Bool { i?.includes(d) ?? true }
        var b = XPBreakdown()
        b.study = Double(sessions.filter { inside($0.date) }.map(\.seconds).reduce(0, +)) / 360
        for a in activities where inside(a.date) {
            switch a.kind {
            case .pushups: b.sport += Double(a.reps ?? 0) / 5
            case .pullups: b.sport += Double(a.reps ?? 0) / 2
            case .plank: b.sport += Double(a.seconds ?? 0) / 30
            case .run: b.sport += (a.km ?? 0) * 10
            case .sport: b.sport += Double(a.seconds ?? 0) / 360
            }
        }
        if i == nil { b.attendance = Double(courses.map(\.attended).reduce(0, +)) * 5 }
        b.tasks = Double(tasks.filter { $0.done && inside($0.deadline) }.count) * 5
            + bankedXP.filter { inside($0.date) }.map(\.amount).reduce(0, +)
        b.habits = Double(i.map { habitChecks(in: $0) } ?? habits.map(\.checks.count).reduce(0, +)) * 3
        b.wasted = Double(waste.filter { inside($0.date) }.map(\.seconds).reduce(0, +)) / 720
        return b
    }

    func personalRecords() -> [PersonalRecord] {
        var out: [PersonalRecord] = []
        func best(_ kind: ActivityKind, id: String, title: String, value: (Activity) -> Double?, display: (Double) -> String, higher: Bool = true) {
            let candidates = activities.filter { $0.kind == kind }.compactMap { a in value(a).map { (a, $0) } }
            guard let top = higher ? candidates.max(by: { $0.1 < $1.1 }) : candidates.min(by: { $0.1 < $1.1 }) else { return }
            out.append(PersonalRecord(id: id, title: title, value: top.1, display: display(top.1), date: top.0.date,
                                      higherIsBetter: higher, kind: kind))
        }
        func bestDay(_ kind: ActivityKind, id: String, title: String) {
            var days: [String: (Double, Date)] = [:]
            for a in activities where a.kind == kind {
                let k = dayKey(a.date)
                days[k] = ((days[k]?.0 ?? 0) + a.metric, a.date)
            }
            guard let top = days.values.max(by: { $0.0 < $1.0 }) else { return }
            out.append(PersonalRecord(id: id, title: title, value: top.0, display: "\(Int(top.0)) reps", date: top.1, kind: kind))
        }
        best(.pushups, id: "pushups.set", title: "Most push-ups at once", value: { a in a.reps.map(Double.init) }, display: { "\(Int($0)) reps" })
        bestDay(.pushups, id: "pushups.day", title: "Most push-ups in a day")
        best(.pullups, id: "pullups.set", title: "Most pull-ups at once", value: { a in a.reps.map(Double.init) }, display: { "\(Int($0)) reps" })
        bestDay(.pullups, id: "pullups.day", title: "Most pull-ups in a day")
        best(.plank, id: "plank.longest", title: "Longest plank", value: { a in a.seconds.map(Double.init) }, display: { formatDuration(Int($0)) })
        best(.run, id: "run.longest", title: "Longest run", value: { $0.km }, display: { String(format: "%.2f km", $0) })
        best(.run, id: "run.pace", title: "Fastest pace (1 km+)",
             value: { a in
                 guard let km = a.km, km >= 1, let s = a.seconds, s > 0 else { return nil }
                 return Double(s) / km
             },
             display: { String(format: "%d:%02d /km", Int($0) / 60, Int($0) % 60) },
             higher: false)
        best(.sport, id: "sport.longest", title: "Longest sport session", value: { a in a.seconds.map(Double.init) }, display: { formatHM(Int($0)) })
        return out
    }
}

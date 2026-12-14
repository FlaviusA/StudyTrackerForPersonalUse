import SwiftUI
import Charts

struct InfoCard: View {
    let title: String
    let value: String
    var color: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(color)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Compact level badge for the sidebar.
struct LevelBadge: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let total = store.totalXP       // counted once per save, not on every redraw
        let xp = max(total, 0)          // levels start at 0 XP
        let lv = Levels.level(for: xp)
        let lo = Levels.threshold(lv), hi = Levels.threshold(lv + 1)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Level \(lv)").font(.caption.bold())
                Text(Levels.title(lv)).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(total.rounded())) XP").font(.caption2).monospacedDigit()
                    .foregroundStyle(total < 0 ? Color.red : Color.secondary)
            }
            ProgressView(value: xp - lo, total: hi - lo).tint(.yellow).controlSize(.small)
        }
        .padding(.horizontal, 12)
        .help("XP rules: " + Levels.rules)
    }
}

struct GoalRow: View {
    let goal: Goal
    let progress: GoalProgress
    var compact = false

    var body: some View {
        let color: Color = progress.over ? .red : (progress.done ? .green : .accentColor)
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: goal.metric.icon).foregroundStyle(color)
                Text("\(goal.period.title) · \(goal.metric.title)").font(compact ? .subheadline : .headline)
                Spacer()
                Text("\(formatGoalNumber(progress.value)) / \(formatGoalNumber(goal.target)) \(goal.metric.unit)")
                    .monospacedDigit().font(compact ? .caption : .body)
                if progress.done && !goal.metric.isLimit { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
            }
            ProgressView(value: min(progress.fraction, 1)).tint(color)
            if !compact {
                Text(statusText).font(.caption).foregroundStyle(progress.over ? .red : .secondary)
            }
        }
    }

    private var statusText: String {
        let unit = goal.metric.unit
        if goal.metric.isLimit {
            return progress.over
                ? "Over the limit by \(formatGoalNumber(progress.value - progress.target)) \(unit)."
                : "\(formatGoalNumber(progress.target - progress.value)) \(unit) left before the limit."
        }
        return progress.done ? "Goal reached 🎉" : "\(formatGoalNumber(progress.target - progress.value)) \(unit) to go."
    }
}

// MARK: - Dashboard (life overview + XP)

struct LifeDashboardView: View {
    @EnvironmentObject var store: Store
    private let cal = Calendar.current

    private struct DayPoint: Identifiable {
        let day: Date, studyH: Double, sportH: Double, wastedH: Double
        var id: Date { day }
    }

    private var last14: [DayPoint] {
        let today = cal.startOfDay(for: Date())
        return (0..<14).reversed().map { off in
            let d = cal.date(byAdding: .day, value: -off, to: today)!
            let i = DateInterval(start: d, duration: 86400)
            return DayPoint(day: d,
                            studyH: store.value(.studyTime, in: i),
                            sportH: Double(store.activities.filter { i.includes($0.date) && $0.kind != .pushups && $0.kind != .pullups }
                                .map { $0.seconds ?? 0 }.reduce(0, +)) / 3600,
                            wastedH: store.value(.wastedLimit, in: i))
        }
    }

    /// Average study time on days with and without a workout (last 30 days).
    private var insight: String? {
        let today = cal.startOfDay(for: Date())
        var active: [Double] = [], rest: [Double] = []
        for off in 0..<30 {
            let d = cal.date(byAdding: .day, value: -off, to: today)!
            let i = DateInterval(start: d, duration: 86400)
            let study = store.value(.studyTime, in: i)
            if store.activities.contains(where: { i.includes($0.date) }) { active.append(study) } else { rest.append(study) }
        }
        guard active.count >= 3, rest.count >= 3 else { return nil }
        let a = active.reduce(0, +) / Double(active.count), r = rest.reduce(0, +) / Double(rest.count)
        return "On days you work out you study \(formatHM(Int(a * 3600))) on average, vs \(formatHM(Int(r * 3600))) on rest days (last 30 days)."
    }

    var body: some View {
        let all = store.xp()
        let xp = max(all.total, 0)          // levels start at 0 XP; the real total can be negative
        let lv = Levels.level(for: xp)
        let lo = Levels.threshold(lv), hi = Levels.threshold(lv + 1)
        let week = store.xp(in: store.interval(.week))
        let today = store.interval(.day)
        let openTasksToday = store.tasks.filter { !$0.done && cal.isDateInToday($0.deadline) }.count
        let habitsDone = store.habits.filter { $0.isChecked(Date()) }.count

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Level
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Level \(lv)").font(.largeTitle.bold())
                        Text(Levels.title(lv)).font(.title2).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(all.total.rounded())) XP").font(.title3.bold()).monospacedDigit()
                            .foregroundStyle(all.total < 0 ? Color.red : Color.primary)
                    }
                    ProgressView(value: xp - lo, total: hi - lo).tint(.yellow)
                    if all.total < 0 {
                        Text("Wasted time has put you below 0 XP. Study, train, tick off tasks or check in habits to climb back.")
                            .font(.caption).foregroundStyle(.red)
                    } else {
                        Text("\(Int(hi - xp)) XP to level \(lv + 1)").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("This week: \(week.total >= 0 ? "+" : "")\(Int(week.total)) XP").font(.subheadline.bold())
                        chip("Study", week.study, .green)
                        chip("Sport", week.sport, .orange)
                        chip("Habits", week.habits, .purple)
                        chip("Tasks", week.tasks, .blue)
                        chip("Wasted", -week.wasted, .red)
                    }
                    Text(Levels.rules).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(14)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))

                // Today
                Text("Today").font(.headline)
                HStack(spacing: 12) {
                    InfoCard(title: "Studied", value: formatHM(Int(store.value(.studyTime, in: today) * 3600)), color: .green)
                    InfoCard(title: "Wasted", value: formatHM(Int(store.value(.wastedLimit, in: today) * 3600)), color: .red)
                    InfoCard(title: "Activities", value: "\(Int(store.value(.workouts, in: today)))", color: .orange)
                    InfoCard(title: "Habits", value: "\(habitsDone) / \(store.habits.count)", color: .purple)
                    InfoCard(title: "Tasks due today", value: "\(openTasksToday)", color: .blue)
                }

                // Goals
                Text("Goals").font(.headline)
                let longActive = store.longGoals.filter { $0.achieved == nil }
                if !longActive.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(longActive) { g in LongGoalHeader(goal: g, progress: store.progress(g), compact: true) }
                    }
                    .padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
                if store.goals.isEmpty && longActive.isEmpty {
                    Text("No goals yet. Add some in Life → Goals.").foregroundStyle(.secondary)
                } else if !store.goals.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(store.goals) { g in GoalRow(goal: g, progress: store.progress(g), compact: true) }
                    }
                    .padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }

                // Life chart
                Text("Last 14 days (hours)").font(.headline)
                Chart {
                    ForEach(last14) { p in
                        BarMark(x: .value("Day", p.day, unit: .day), y: .value("Hours", p.studyH))
                            .foregroundStyle(by: .value("Type", "Study")).position(by: .value("Type", "Study"))
                        BarMark(x: .value("Day", p.day, unit: .day), y: .value("Hours", p.sportH))
                            .foregroundStyle(by: .value("Type", "Sport")).position(by: .value("Type", "Sport"))
                        BarMark(x: .value("Day", p.day, unit: .day), y: .value("Hours", p.wastedH))
                            .foregroundStyle(by: .value("Type", "Wasted")).position(by: .value("Type", "Wasted"))
                    }
                }
                .chartForegroundStyleScale(["Study": Color.green, "Sport": Color.orange, "Wasted": Color.red])
                .frame(height: 220)
                Text("Sport hours count plank, running and sports time (push-ups and pull-ups have no duration).")
                    .font(.caption).foregroundStyle(.secondary)

                if let insight {
                    Label(insight, systemImage: "lightbulb.fill").foregroundStyle(.yellow)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding()
        }
        .navigationTitle("Life Dashboard")
    }

    private func chip(_ title: String, _ v: Double, _ color: Color) -> some View {
        Text("\(title) \(v >= 0 ? "+" : "")\(Int(v))")
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Goals

struct GoalsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Goal?
    @State private var isNew = false
    @State private var editingLong: LongGoal?
    @State private var isNewLong = false
    @State private var showAchieved = false

    private var activeLong: [LongGoal] { store.longGoals.filter { $0.achieved == nil } }
    private var achievedLong: [LongGoal] {
        store.longGoals.filter { $0.achieved != nil }.sorted { ($0.achieved ?? .distantPast) > ($1.achieved ?? .distantPast) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Long-term goals
                Text("Long-term goals").font(.title3.bold())
                if store.longGoals.isEmpty {
                    Text("Your own big goals with an optional deadline, e.g. “Read 24 books in 2027”, “Save 5000 lei”, “500 h of study by June” or “Learn Spanish” as a list of steps.")
                        .foregroundStyle(.secondary)
                }
                ForEach(activeLong) { g in
                    LongGoalCard(goal: g) { isNewLong = false; editingLong = g }
                }
                Button(action: newLong) { Label("Add long-term goal", systemImage: "plus") }
                if !achievedLong.isEmpty {
                    DisclosureGroup("Achieved (\(achievedLong.count))", isExpanded: $showAchieved) {
                        VStack(spacing: 12) {
                            ForEach(achievedLong) { g in
                                LongGoalCard(goal: g) { isNewLong = false; editingLong = g }
                            }
                        }
                        .padding(.top, 6)
                    }
                }

                Divider().padding(.vertical, 6)

                // Recurring goals
                Text("Daily, weekly and monthly goals").font(.title3.bold())
                if store.goals.isEmpty {
                    Text("Set targets like “15 h study per week”, “100 push-ups a day” or “at most 7 h wasted per week”.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.goals) { g in
                    HStack(alignment: .top, spacing: 12) {
                        GoalRow(goal: g, progress: store.progress(g))
                        Button { isNew = false; editing = g } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                        Button(role: .destructive) { store.goals.removeAll { $0.id == g.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                    .padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
                Button(action: newRecurring) { Label("Add daily/weekly/monthly goal", systemImage: "plus") }
            }
            .padding()
        }
        .navigationTitle("Goals")
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("Long-term goal…", action: newLong)
                    Button("Daily, weekly or monthly goal…", action: newRecurring)
                } label: {
                    Label("Add goal", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { g in
            GoalSheet(goal: g, isNew: isNew) { saved in
                if let i = store.goals.firstIndex(where: { $0.id == saved.id }) { store.goals[i] = saved } else { store.goals.append(saved) }
            }
        }
        .sheet(item: $editingLong) { g in
            LongGoalSheet(goal: g, isNew: isNewLong) { saved in
                if let i = store.longGoals.firstIndex(where: { $0.id == saved.id }) { store.longGoals[i] = saved } else { store.longGoals.append(saved) }
            }
        }
    }

    private func newLong() { isNewLong = true; editingLong = LongGoal() }
    private func newRecurring() { isNew = true; editing = Goal(metric: .studyTime, period: .week, target: 10) }
}

struct GoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var goal: Goal
    let isNew: Bool
    var onSave: (Goal) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New goal" : "Edit goal").font(.title2.bold())
            Picker("What", selection: $goal.metric) {
                ForEach(GoalMetric.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
            }
            Picker("Period", selection: $goal.period) {
                ForEach(GoalPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).fixedSize()
            HStack {
                Text(goal.metric.isLimit ? "At most" : "Target")
                TextField("", value: $goal.target, format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 80)
                Text(goal.metric.unit).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(isNew ? "Add" : "Save") { onSave(goal); dismiss() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return).disabled(goal.target <= 0)
            }
        }
        .padding(20).frame(width: 420)
    }
}

// MARK: - Habits

struct HabitsView: View {
    @EnvironmentObject var store: Store
    @State private var newName = ""
    private let cal = Calendar.current

    private var lastDays: [Date] {
        let today = cal.startOfDay(for: Date())
        return (0..<7).reversed().map { cal.date(byAdding: .day, value: -$0, to: today)! }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("New habit (e.g. Read 20 pages, No TikTok before noon)", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add habit", action: add)
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
            Divider()
            if store.habits.isEmpty {
                Spacer()
                Text("Add a habit, then tick it off each day to build a streak.").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        HStack(spacing: 0) {
                            Text("Habit").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            ForEach(lastDays, id: \.self) { d in
                                Text(cal.isDateInToday(d) ? "Today" : d.formatted(.dateTime.weekday(.abbreviated)))
                                    .font(.caption).foregroundStyle(.secondary).frame(width: 44)
                            }
                            Text("Streak").font(.caption).foregroundStyle(.secondary).frame(width: 110)
                            Spacer().frame(width: 30)
                        }
                        ForEach($store.habits) { $habit in
                            HStack(spacing: 0) {
                                TextField("Habit", text: $habit.name).textFieldStyle(.plain).font(.headline)
                                Spacer()
                                ForEach(lastDays, id: \.self) { d in
                                    Toggle("", isOn: Binding(get: { habit.isChecked(d) }, set: { _ in habit.toggle(d) }))
                                        .toggleStyle(.checkbox).labelsHidden().frame(width: 44)
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("🔥 \(habit.currentStreak) day\(habit.currentStreak == 1 ? "" : "s")").font(.subheadline.bold())
                                    Text("best \(habit.bestStreak)").font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(width: 110, alignment: .leading)
                                Button(role: .destructive) { store.habits.removeAll { $0.id == habit.id } } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless).frame(width: 30)
                            }
                            .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("Habits")
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.habits.append(Habit(name: name))
        newName = ""
    }
}

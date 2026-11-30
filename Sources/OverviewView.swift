import SwiftUI
import Charts

struct OverviewView: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Trends").tag(0)
                Text("Studying").tag(1)
                Text("Wasted time").tag(2)
                Text("Attendance").tag(3)
            }
            .pickerStyle(.segmented).frame(width: 460).padding()
            ScrollView {
                switch tab {
                case 0: TrendsOverview()
                case 1: StudyOverview()
                case 2: WasteOverview()
                default: AttendanceOverview()
                }
            }
        }
        .navigationTitle("Overview")
        .toolbar { ToolbarItemGroup { UnitPicker(); ExportMenu() } }
    }
}

private func card(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.caption).foregroundStyle(.secondary)
        Text(value).font(.title3.bold()).lineLimit(1)
    }
    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
}

struct StudyOverview: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    private let cal = Calendar.current

    private var days: Set<Date> { Set(store.sessions.map { cal.startOfDay(for: $0.date) }) }
    private var total: Int { store.sessions.map(\.seconds).reduce(0, +) }

    private var currentStreak: Int {
        var d = cal.startOfDay(for: Date())
        if !days.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while days.contains(d) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }
    private var longestStreak: Int {
        let sorted = days.sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in sorted {
            if let p = prev, cal.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else { run = 1 }
            best = max(best, run); prev = d
        }
        return best
    }
    private var last7: [(day: Date, seconds: Int)] {
        (0..<7).reversed().map { off in
            let d = cal.date(byAdding: .day, value: -off, to: cal.startOfDay(for: Date()))!
            let m = store.sessions.filter { cal.isDate($0.date, inSameDayAs: d) }.map(\.seconds).reduce(0, +)
            return (d, m)
        }
    }
    private var weekly: [(week: Date, seconds: Int)] {
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        return (0..<8).reversed().map { off in
            let w = cal.date(byAdding: .weekOfYear, value: -off, to: thisWeek)!
            let end = cal.date(byAdding: .day, value: 7, to: w)!
            let m = store.sessions.filter { $0.date >= w && $0.date < end }.map(\.seconds).reduce(0, +)
            return (w, m)
        }
    }
    private var bySubject: [(name: String, seconds: Int)] {
        Dictionary(grouping: store.sessions, by: \.subject)
            .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }
            .sorted { $0.seconds > $1.seconds }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                card("All-time study", unit.format(total))
                card("Sessions", "\(store.sessions.count)")
                card("Days studied", "\(days.count)")
                card("Avg per study day", days.isEmpty ? "–" : unit.format(total / days.count))
            }
            HStack(spacing: 12) {
                card("Current streak", "\(currentStreak) day\(currentStreak == 1 ? "" : "s")")
                card("Longest streak", "\(longestStreak) day\(longestStreak == 1 ? "" : "s")")
                card("Last 7 days", unit.format(last7.map(\.seconds).reduce(0, +)))
                card("Top subject", bySubject.first?.name ?? "–")
            }
            if store.sessions.isEmpty {
                Text("Log some study sessions to see stats here.").foregroundStyle(.secondary)
            } else {
                Text("Last 7 days (\(unit.axisName))").font(.headline)
                Chart(last7, id: \.day) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("Hours", unit.chartValue(d.seconds)))
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 170)

                Text("Last 8 weeks (\(unit.axisName))").font(.headline)
                Chart(weekly, id: \.week) { w in
                    BarMark(x: .value("Week", w.week, unit: .weekOfYear), y: .value("Hours", unit.chartValue(w.seconds)))
                }
                .frame(height: 170)

                Text("All-time by subject").font(.headline)
                Chart(bySubject, id: \.name) { s in
                    BarMark(x: .value("Hours", unit.chartValue(s.seconds)), y: .value("Subject", s.name))
                        .annotation(position: .trailing) { Text(unit.format(s.seconds)).font(.caption) }
                }
                .frame(height: CGFloat(max(bySubject.count, 1)) * 36 + 20)
            }
        }
        .padding()
    }
}

struct AttendanceOverview: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm

    var body: some View {
        let courses = store.courses
        let reached = courses.filter(\.reached).count
        let attended = courses.map(\.attended).reduce(0, +)
        let required = courses.map(\.required).reduce(0, +)
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                card("Subjects", "\(courses.count)")
                card("Minimum reached", "\(reached) / \(courses.count)")
                card("Classes attended", "\(attended)")
                card("Progress to minimums", required == 0 ? "–" : "\(min(100, attended * 100 / required))%")
            }
            if courses.isEmpty {
                Text("Add subjects in the Attendance tab to see stats here.").foregroundStyle(.secondary)
            } else {
                Text("Attended vs required").font(.headline)
                Chart {
                    ForEach(courses) { c in
                        BarMark(x: .value("Classes", c.attended), y: .value("Subject", c.name))
                            .foregroundStyle(by: .value("Type", "Attended"))
                        BarMark(x: .value("Classes", max(c.required - c.attended, 0)), y: .value("Subject", c.name))
                            .foregroundStyle(by: .value("Type", "Still needed"))
                    }
                }
                .chartForegroundStyleScale(["Attended": Color.green, "Still needed": Color.gray.opacity(0.4)])
                .frame(height: CGFloat(courses.count) * 40 + 50)

                Text("Per subject").font(.headline)
                ForEach(courses) { c in
                    let total = max(c.checks.count, 1)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(c.name).font(.headline)
                            if c.reached { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
                            Spacer()
                            Text("\(c.attended) / \(c.required) required")
                        }
                        ProgressView(value: Double(min(c.attended, c.required)), total: Double(max(c.required, 1)))
                            .tint(c.reached ? .green : .accentColor)
                        Text("\(c.attended) of \(total) classes attended (\(c.attended * 100 / total)%) · \(c.missedCount) missed · \(c.upcoming) still to come")
                            .font(.caption).foregroundStyle(.secondary)
                        Label(c.outlook.text, systemImage: c.outlook.icon)
                            .font(.caption.bold())
                            .foregroundStyle(c.outlook.severity == 2 ? .red : c.outlook.severity == 1 ? .orange : .green)
                    }
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding()
    }
}

struct WasteOverview: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    private let cal = Calendar.current

    private func wasted(on d: Date) -> Int {
        store.waste.filter { cal.isDate($0.date, inSameDayAs: d) }.map(\.seconds).reduce(0, +)
    }
    private func studied(on d: Date) -> Int {
        store.sessions.filter { cal.isDate($0.date, inSameDayAs: d) }.map(\.seconds).reduce(0, +)
    }

    private var total: Int { store.waste.map(\.seconds).reduce(0, +) }
    private var days: Set<Date> { Set(store.waste.map { cal.startOfDay(for: $0.date) }) }
    private var thisWeek: Int {
        let w = cal.dateInterval(of: .weekOfYear, for: Date())!
        return store.waste.filter { $0.date >= w.start && $0.date < w.end }.map(\.seconds).reduce(0, +)
    }
    private var lastWeek: Int {
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let prev = cal.date(byAdding: .day, value: -7, to: start)!
        return store.waste.filter { $0.date >= prev && $0.date < start }.map(\.seconds).reduce(0, +)
    }
    private var last7: [(day: Date, studied: Int, wasted: Int)] {
        (0..<7).reversed().map { off in
            let d = cal.date(byAdding: .day, value: -off, to: cal.startOfDay(for: Date()))!
            return (d, studied(on: d), wasted(on: d))
        }
    }
    private var weekly: [(week: Date, seconds: Int)] {
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        return (0..<8).reversed().map { off in
            let w = cal.date(byAdding: .weekOfYear, value: -off, to: thisWeek)!
            let end = cal.date(byAdding: .day, value: 7, to: w)!
            return (w, store.waste.filter { $0.date >= w && $0.date < end }.map(\.seconds).reduce(0, +))
        }
    }
    private var byApp: [(name: String, seconds: Int)] {
        Dictionary(grouping: store.waste, by: \.app)
            .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }
            .sorted { $0.seconds > $1.seconds }
    }
    private var studyTotal: Int { store.sessions.map(\.seconds).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                card("All-time wasted", unit.format(total))
                card("This week", unit.format(thisWeek))
                card("Last week", unit.format(lastWeek))
                card("Avg per logged day", days.isEmpty ? "–" : unit.format(total / days.count))
            }
            HStack(spacing: 12) {
                card("Top time sink", byApp.first?.name ?? "–")
                card("Studied (all time)", unit.format(studyTotal))
                card("Wasted vs studied", studyTotal == 0 ? "–" : "\(total * 100 / studyTotal)%")
                card("Entries", "\(store.waste.count)")
            }
            if store.waste.isEmpty {
                Text("Log time in the Time Audit tab to see stats here.").foregroundStyle(.secondary)
            } else {
                Text("Last 7 days: studied vs wasted (\(unit.axisName))").font(.headline)
                Chart {
                    ForEach(last7, id: \.day) { d in
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("Hours", unit.chartValue(d.studied)))
                            .foregroundStyle(by: .value("Type", "Studied"))
                            .position(by: .value("Type", "Studied"))
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("Hours", unit.chartValue(d.wasted)))
                            .foregroundStyle(by: .value("Type", "Wasted"))
                            .position(by: .value("Type", "Wasted"))
                    }
                }
                .chartForegroundStyleScale(["Studied": Color.green, "Wasted": Color.orange])
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 190)

                Text("Last 8 weeks wasted (\(unit.axisName))").font(.headline)
                Chart(weekly, id: \.week) { w in
                    BarMark(x: .value("Week", w.week, unit: .weekOfYear), y: .value("Hours", unit.chartValue(w.seconds)))
                        .foregroundStyle(.orange)
                }
                .frame(height: 170)

                Text("All-time by app").font(.headline)
                Chart(byApp, id: \.name) { a in
                    BarMark(x: .value("Hours", unit.chartValue(a.seconds)), y: .value("App", a.name))
                        .foregroundStyle(.orange)
                        .annotation(position: .trailing) { Text(unit.format(a.seconds)).font(.caption) }
                }
                .frame(height: CGFloat(max(byApp.count, 1)) * 36 + 20)
            }
        }
        .padding()
    }
}

struct TrendsOverview: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    @AppStorage("overview.trendDays") private var days = 30
    private let cal = Calendar.current

    struct DayPoint: Identifiable {
        let day: Date
        let studied: Int
        let wasted: Int
        var id: Date { day }
        /// Share of tracked time spent studying, 0–100. nil when nothing was logged that day.
        var share: Double? {
            let total = studied + wasted
            return total == 0 ? nil : Double(studied) / Double(total) * 100
        }
    }

    private var points: [DayPoint] {
        var studied: [Date: Int] = [:], wasted: [Date: Int] = [:]
        for s in store.sessions { studied[cal.startOfDay(for: s.date), default: 0] += s.seconds }
        for w in store.waste { wasted[cal.startOfDay(for: w.date), default: 0] += w.seconds }
        let today = cal.startOfDay(for: Date())
        return (0..<days).reversed().map { off in
            let d = cal.date(byAdding: .day, value: -off, to: today)!
            return DayPoint(day: d, studied: studied[d] ?? 0, wasted: wasted[d] ?? 0)
        }
    }

    var body: some View {
        let pts = points
        let studied = pts.map(\.studied).reduce(0, +)
        let wasted = pts.map(\.wasted).reduce(0, +)
        let avg = studied / max(days, 1)
        let sharePts = pts.filter { $0.share != nil }
        VStack(alignment: .leading, spacing: 20) {
            Picker("Range", selection: $days) {
                Text("7 days").tag(7)
                Text("14 days").tag(14)
                Text("30 days").tag(30)
                Text("90 days").tag(90)
            }
            .pickerStyle(.segmented).fixedSize()

            HStack(spacing: 12) {
                card("Studied", unit.format(studied))
                card("Avg studied per day", unit.format(avg))
                card("Wasted", unit.format(wasted))
                card("Studied share", studied + wasted == 0 ? "–" : "\(studied * 100 / (studied + wasted))%")
            }

            Text("Time studied per day (\(unit.axisName))").font(.headline)
            Chart {
                ForEach(pts) { p in
                    AreaMark(x: .value("Day", p.day, unit: .day), y: .value(unit.axisName, unit.chartValue(p.studied)))
                        .foregroundStyle(Color.green.opacity(0.18))
                    LineMark(x: .value("Day", p.day, unit: .day), y: .value(unit.axisName, unit.chartValue(p.studied)))
                        .foregroundStyle(Color.green)
                    if days <= 30 {
                        PointMark(x: .value("Day", p.day, unit: .day), y: .value(unit.axisName, unit.chartValue(p.studied)))
                            .foregroundStyle(Color.green).symbolSize(20)
                    }
                }
                if studied > 0 {
                    RuleMark(y: .value("Average", unit.chartValue(avg)))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("avg \(unit.format(avg))").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .frame(height: 210)

            Text("Studied vs wasted per day").font(.headline)
            Text("Share of tracked time spent studying: studied ÷ (studied + wasted). 100% = only studied, 0% = only wasted. Days with nothing logged are skipped.")
                .font(.caption).foregroundStyle(.secondary)
            if sharePts.isEmpty {
                Text("Log study sessions and wasted time to see this graph.").foregroundStyle(.secondary)
            } else {
                Chart {
                    RuleMark(y: .value("Even", 50))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("50% – equal").font(.caption2).foregroundStyle(.secondary)
                        }
                    ForEach(sharePts) { p in
                        LineMark(x: .value("Day", p.day, unit: .day), y: .value("Studied share", p.share!))
                            .foregroundStyle(Color.blue)
                        PointMark(x: .value("Day", p.day, unit: .day), y: .value("Studied share", p.share!))
                            .foregroundStyle(p.share! >= 50 ? Color.green : Color.orange)
                            .symbolSize(30)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 25, 50, 75, 100]) { v in
                        AxisGridLine()
                        AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") }
                    }
                }
                .frame(height: 210)
            }
        }
        .padding()
    }
}

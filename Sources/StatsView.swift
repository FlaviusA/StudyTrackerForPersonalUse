import SwiftUI
import Charts

enum StatsPeriod: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month"
    var id: String { rawValue }
    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }
}

struct StatsView: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    @AppStorage("stats.period") private var period: StatsPeriod = .month
    @State private var anchor = Date()
    private let cal = Calendar.current

    // MARK: period data
    private var range: (start: Date, end: Date) {
        switch period {
        case .day:
            let s = cal.startOfDay(for: anchor)
            return (s, cal.date(byAdding: .day, value: 1, to: s)!)
        case .week:
            let i = cal.dateInterval(of: .weekOfYear, for: anchor)!
            return (i.start, i.end)
        case .month:
            let s = anchor.startOfMonth
            return (s, cal.date(byAdding: .month, value: 1, to: s)!)
        }
    }
    private var sessions: [StudySession] {
        let r = range
        return store.sessions.filter { $0.date >= r.start && $0.date < r.end }.sorted { $0.date < $1.date }
    }
    private var total: Int { sessions.map(\.seconds).reduce(0, +) }
    private var dayTotals: [Date: Int] {
        Dictionary(grouping: sessions, by: { cal.startOfDay(for: $0.date) }).mapValues { $0.map(\.seconds).reduce(0, +) }
    }
    private var daysInPeriod: Int { cal.dateComponents([.day], from: range.start, to: range.end).day ?? 1 }
    private var bySubject: [(name: String, seconds: Int)] {
        Dictionary(grouping: sessions, by: \.subject)
            .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }
            .sorted { $0.seconds > $1.seconds }
    }
    /// Bars for the main chart: days of the month, days of the week, or hours of the day.
    private var buckets: [(index: Int, label: String, seconds: Int)] {
        let r = range
        switch period {
        case .month:
            return (0..<daysInPeriod).map { i in
                let d = cal.date(byAdding: .day, value: i, to: r.start)!
                return (i + 1, "\(i + 1)", dayTotals[d] ?? 0)
            }
        case .week:
            return (0..<7).map { i in
                let d = cal.date(byAdding: .day, value: i, to: r.start)!
                return (i, d.formatted(.dateTime.weekday(.abbreviated)), dayTotals[d] ?? 0)
            }
        case .day:
            return (0..<24).map { h in
                let secs = sessions.filter { cal.component(.hour, from: $0.date) == h }.map(\.seconds).reduce(0, +)
                return (h, String(format: "%02d", h), secs)
            }
        }
    }
    private var title: String {
        let r = range
        switch period {
        case .day: return r.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        case .week:
            let last = cal.date(byAdding: .day, value: 6, to: r.start)!
            return "\(r.start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated).year()))"
        case .month: return r.start.formatted(.dateTime.month(.wide).year())
        }
    }
    private var chartHeading: String {
        switch period {
        case .day: return "Per hour (\(unit.axisName))"
        default: return "Per day (\(unit.axisName))"
        }
    }

    // MARK: view
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Period", selection: $period) {
                    ForEach(StatsPeriod.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).frame(width: 260)

                HStack {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    Text(title).font(.title2.bold()).frame(minWidth: 240)
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    Spacer()
                    Button(period == .day ? "Today" : "This \(period.rawValue.lowercased())") { anchor = Date() }
                }

                cards

                if sessions.isEmpty {
                    Text("No study sessions in this \(period.rawValue.lowercased()).").foregroundStyle(.secondary)
                } else {
                    Text(chartHeading).font(.headline)
                    Chart(buckets, id: \.index) { b in
                        BarMark(x: .value("When", b.index), y: .value(unit.axisName, unit.chartValue(b.seconds)))
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: period == .month ? 10 : (period == .week ? 7 : 8))) { v in
                            AxisGridLine()
                            AxisValueLabel {
                                if let i = v.as(Int.self), let b = buckets.first(where: { $0.index == i }) { Text(b.label) }
                            }
                        }
                    }
                    .frame(height: 180)

                    Text("By subject").font(.headline)
                    Chart(bySubject, id: \.name) { s in
                        BarMark(x: .value(unit.axisName, unit.chartValue(s.seconds)), y: .value("Subject", s.name))
                            .annotation(position: .trailing) { Text(unit.format(s.seconds)).font(.caption) }
                    }
                    .frame(height: CGFloat(max(bySubject.count, 1)) * 36 + 20)
                }

                if period == .day && !sessions.isEmpty {
                    Text("Sessions").font(.headline)
                    ForEach(sessions) { s in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(s.subject).font(.headline)
                                Text(s.date.formatted(date: .omitted, time: .shortened) + (s.notes.isEmpty ? "" : " · \(s.notes)"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(unit.format(s.seconds)).monospacedDigit()
                        }
                        .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                if period == .month {
                    Text("Days studied").font(.headline)
                    calendarGrid
                }
            }
            .padding()
        }
        .navigationTitle("Time Stats")
        .toolbar { ToolbarItemGroup { UnitPicker(); ExportMenu() } }
    }

    @ViewBuilder private var cards: some View {
        HStack(spacing: 12) {
            card("Total time", unit.format(total))
            if period == .day {
                card("Sessions", "\(sessions.count)")
                card("Longest session", sessions.isEmpty ? "–" : unit.format(sessions.map(\.seconds).max() ?? 0))
            } else {
                card("Days studied", "\(dayTotals.count) / \(daysInPeriod)")
                card("Avg per study day", dayTotals.isEmpty ? "–" : unit.format(total / dayTotals.count))
            }
            card("Top subject", bySubject.first?.name ?? "–")
        }
    }

    private func shift(_ n: Int) { anchor = cal.date(byAdding: period.component, value: n, to: anchor)! }

    private func card(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).lineLimit(1)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var calendarGrid: some View {
        let start = range.start
        let first = cal.component(.weekday, from: start)
        let lead = (first - cal.firstWeekday + 7) % 7
        let perDay: [Int: Int] = Dictionary(uniqueKeysWithValues: dayTotals.map { (cal.component(.day, from: $0.key), $0.value) })
        let maxSec = max(perDay.values.max() ?? 1, 1)
        let symbols = (0..<7).map { cal.shortWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(symbols, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 40) }
                ForEach(1...daysInPeriod, id: \.self) { d in
                    let m = perDay[d] ?? 0
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(m == 0 ? Color.secondary.opacity(0.12)
                                         : Color.green.opacity(0.3 + 0.7 * Double(m) / Double(maxSec)))
                        VStack(spacing: 0) {
                            Text("\(d)").font(.caption.bold())
                            if m > 0 { Text(formatHM(m)).font(.system(size: 9)) }
                        }
                    }
                    .frame(height: 40)
                }
            }
        }
        .frame(maxWidth: 560)
    }
}

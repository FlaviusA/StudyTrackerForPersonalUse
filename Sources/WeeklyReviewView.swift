import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers

struct WeeklyReviewView: View {
    @EnvironmentObject var store: Store
    @State private var weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start
    private let cal = Calendar.current

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    Text(weekTitle(weekStart)).font(.title2.bold()).frame(minWidth: 240)
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    Spacer()
                    Button("Last week") { weekStart = cal.date(byAdding: .weekOfYear, value: -1, to: thisWeek)! }
                    Button("This week") { weekStart = thisWeek }
                }
                WeeklyReportContent(weekStart: weekStart, forPrint: false)
            }
            .padding()
        }
        .navigationTitle("Weekly Review")
        .toolbar {
            ToolbarItem {
                Button { exportPDF() } label: { Label("Export PDF", systemImage: "square.and.arrow.up") }
                    .help("Save this week's review as a PDF")
            }
        }
    }

    private var thisWeek: Date { cal.dateInterval(of: .weekOfYear, for: Date())!.start }
    private func shift(_ n: Int) { weekStart = cal.date(byAdding: .weekOfYear, value: n, to: weekStart)! }

    @MainActor private func exportPDF() {
        let content = VStack(alignment: .leading, spacing: 16) {
            Text("Weekly Review · \(weekTitle(weekStart))").font(.title.bold())
            WeeklyReportContent(weekStart: weekStart, forPrint: true)
        }
        .padding(32)
        .frame(width: 840)
        .background(Color.white)
        .environmentObject(store)
        .environment(\.colorScheme, .light)

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "weekly-review-\(dayKey(weekStart)).pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let renderer = ImageRenderer(content: content)
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
        }
        NSWorkspace.shared.open(url)
    }
}

func weekTitle(_ start: Date) -> String {
    let last = Calendar.current.date(byAdding: .day, value: 6, to: start)!
    return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated).year()))"
}

/// The review itself; used on screen and for the PDF.
struct WeeklyReportContent: View {
    @EnvironmentObject var store: Store
    let weekStart: Date
    let forPrint: Bool
    private let cal = Calendar.current

    private var week: DateInterval { DateInterval(start: weekStart, end: cal.date(byAdding: .day, value: 7, to: weekStart)!) }
    private var prev: DateInterval { DateInterval(start: cal.date(byAdding: .day, value: -7, to: weekStart)!, end: weekStart) }
    private var days: [Date] { (0..<7).map { cal.date(byAdding: .day, value: $0, to: weekStart)! } }
    private var isCurrent: Bool { week.includes(Date()) }
    /// Days of the week that have already started (all 7 for past weeks).
    private var elapsedDays: [Date] { days.filter { $0 <= Date() } }

    private struct DayBar: Identifiable { let day: Date; let type: String; let hours: Double; var id: String { "\(day)\(type)" } }

    var body: some View {
        let study = store.value(.studyTime, in: week), prevStudy = store.value(.studyTime, in: prev)
        let wasted = store.value(.wastedLimit, in: week), prevWasted = store.value(.wastedLimit, in: prev)
        let acts = store.value(.workouts, in: week), prevActs = store.value(.workouts, in: prev)
        let xp = store.xp(in: week).total, prevXP = store.xp(in: prev).total

        VStack(alignment: .leading, spacing: 20) {
            if isCurrent { Text("This week so far – compared with the whole previous week.").font(.caption).foregroundStyle(.secondary) }

            HStack(spacing: 12) {
                compareCard("Studied", formatHM(Int(study * 3600)), now: study, before: prevStudy, higherIsGood: true)
                compareCard("Wasted", formatHM(Int(wasted * 3600)), now: wasted, before: prevWasted, higherIsGood: false)
                compareCard("Activities", "\(Int(acts))", now: acts, before: prevActs, higherIsGood: true)
                compareCard("XP gained", "\(Int(xp))", now: xp, before: prevXP, higherIsGood: true)
            }

            section("Day by day (hours)") {
                Chart(days.flatMap { d -> [DayBar] in
                    let i = DateInterval(start: d, duration: 86400)
                    return [DayBar(day: d, type: "Studied", hours: store.value(.studyTime, in: i)),
                            DayBar(day: d, type: "Wasted", hours: store.value(.wastedLimit, in: i))]
                }) { b in
                    BarMark(x: .value("Day", b.day, unit: .day), y: .value("Hours", b.hours))
                        .foregroundStyle(by: .value("Type", b.type)).position(by: .value("Type", b.type))
                }
                .chartForegroundStyleScale(["Studied": Color.green, "Wasted": Color.red])
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 180)
            }

            let subjects = Dictionary(grouping: store.sessions.filter { week.includes($0.date) }, by: \.subject)
                .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }.sorted { $0.seconds > $1.seconds }
            if !subjects.isEmpty {
                section("Study by subject") {
                    VStack(spacing: 6) {
                        ForEach(subjects, id: \.name) { s in
                            HStack {
                                Text(s.name)
                                Spacer()
                                Text(formatHM(s.seconds)).monospacedDigit()
                            }
                            ProgressView(value: Double(s.seconds), total: Double(subjects[0].seconds)).tint(.green)
                        }
                    }
                }
            }

            if !store.goals.isEmpty {
                section("Goals") {
                    VStack(alignment: .leading, spacing: 8) { ForEach(store.goals) { goalLine($0) } }
                }
            }

            section("Highlights") {
                VStack(alignment: .leading, spacing: 8) {
                    let lines = highlights
                    if lines.isEmpty { Text("Nothing logged this week yet.").foregroundStyle(.secondary) }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        Label { Text(l.text) } icon: { Image(systemName: l.icon).foregroundStyle(l.color) }
                    }
                }
            }

            if week.end >= cal.date(byAdding: .day, value: -7, to: Date())! {
                let coming = comingUp
                if !coming.isEmpty {
                    section("Coming up") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(coming.enumerated()), id: \.offset) { _, l in
                                Label { Text(l.text) } icon: { Image(systemName: l.icon).foregroundStyle(l.color) }
                            }
                        }
                    }
                }
            }

            section("My notes for this week") {
                if forPrint {
                    Text((store.weekNotes[dayKey(weekStart)] ?? "").isEmpty ? "–" : store.weekNotes[dayKey(weekStart)]!)
                } else {
                    TextEditor(text: Binding(get: { store.weekNotes[dayKey(weekStart)] ?? "" },
                                             set: { store.weekNotes[dayKey(weekStart)] = $0.isEmpty ? nil : $0 }))
                        .font(.body)
                        .frame(minHeight: 90)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    Text("What went well? What will you change next week?").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: pieces

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }

    private func compareCard(_ title: String, _ value: String, now: Double, before: Double, higherIsGood: Bool) -> some View {
        let diff = now - before
        let good = higherIsGood ? diff >= 0 : diff <= 0
        let pct = before > 0 ? Int((abs(diff) / before * 100).rounded()) : nil
        let change: String
        if diff == 0 { change = "same as last week" }
        else if let pct { change = "\(diff > 0 ? "▲" : "▼") \(pct)% vs last week" }
        else { change = diff > 0 ? "▲ up from 0" : "▼ down from 0" }
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).lineLimit(1)
            Text(change).font(.caption).foregroundStyle(diff == 0 ? Color.secondary : (good ? Color.green : Color.red))
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func goalLine(_ g: Goal) -> some View {
        let unit = g.metric.unit
        let text: String
        let ok: Bool
        switch g.period {
        case .week:
            let p = store.progress(g, at: weekStart)
            text = "\(formatGoalNumber(p.value)) / \(formatGoalNumber(g.target)) \(unit)"
            ok = p.done
        case .day:
            let hits = elapsedDays.filter { store.progress(g, at: $0).done }.count
            text = "reached on \(hits) of \(elapsedDays.count) day\(elapsedDays.count == 1 ? "" : "s")"
            ok = !elapsedDays.isEmpty && hits == elapsedDays.count
        case .month:
            let p = store.progress(g, at: min(week.end.addingTimeInterval(-1), Date()))
            text = "month so far: \(formatGoalNumber(p.value)) / \(formatGoalNumber(g.target)) \(unit)"
            ok = p.done
        }
        return HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .green : .secondary)
            Text("\(g.period.title) · \(g.metric.title)")
            Spacer()
            Text(text).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private struct Line { let icon: String; let color: Color; let text: String }

    private var highlights: [Line] {
        var out: [Line] = []
        let sessions = store.sessions.filter { week.includes($0.date) }
        let perDay = days.map { d in (d, store.value(.studyTime, in: DateInterval(start: d, duration: 86400))) }
        if let best = perDay.max(by: { $0.1 < $1.1 }), best.1 > 0 {
            out.append(Line(icon: "star.fill", color: .yellow,
                            text: "Best study day: \(best.0.formatted(.dateTime.weekday(.wide))) – \(formatHM(Int(best.1 * 3600)))"))
        }
        if let longest = sessions.max(by: { $0.seconds < $1.seconds }) {
            out.append(Line(icon: "timer", color: .green,
                            text: "Longest session: \(formatHM(longest.seconds)) of \(longest.subject) (\(longest.date.formatted(.dateTime.weekday(.wide))))"))
        }
        let sinks = Dictionary(grouping: store.waste.filter { week.includes($0.date) }, by: \.app)
            .mapValues { $0.map(\.seconds).reduce(0, +) }
        if let top = sinks.max(by: { $0.value < $1.value }) {
            out.append(Line(icon: "hourglass", color: .red, text: "Top time sink: \(top.key) – \(formatHM(top.value))"))
        }
        let acts = store.activities.filter { week.includes($0.date) }
        let sport = ActivityKind.allCases.compactMap { k -> String? in
            let v = acts.filter { $0.kind == k }.map(\.metric).reduce(0, +)
            return v > 0 ? "\(k.title) \(k.formatTotal(v))" : nil
        }
        if !sport.isEmpty { out.append(Line(icon: "figure.run", color: .orange, text: "Sport: " + sport.joined(separator: " · "))) }
        let records = store.personalRecords().filter { week.includes($0.date) }
        for r in records {
            out.append(Line(icon: "trophy.fill", color: .yellow, text: "Personal record: \(r.title) – \(r.display)"))
        }
        if !store.habits.isEmpty && !elapsedDays.isEmpty {
            let done = store.habits.reduce(0) { sum, h in sum + elapsedDays.filter { h.isChecked($0) }.count }
            let possible = store.habits.count * elapsedDays.count
            out.append(Line(icon: "checkmark.circle.fill", color: .purple,
                            text: "Habits: \(done) of \(possible) check-ins (\(done * 100 / max(possible, 1))%)"))
        }
        let weekTasks = store.tasks.filter { week.includes($0.deadline) }
        if !weekTasks.isEmpty {
            let done = weekTasks.filter(\.done).count
            let overdue = weekTasks.filter { !$0.done && $0.deadline < Date() }.count
            out.append(Line(icon: "list.bullet.clipboard", color: .blue,
                            text: "Tasks due this week: \(done) of \(weekTasks.count) done" + (overdue > 0 ? ", \(overdue) overdue" : "")))
            let boxed = weekTasks.filter { $0.done && $0.estimate != nil && ($0.spent ?? 0) > 0 }
            if !boxed.isEmpty {
                let within = boxed.filter { ($0.spent ?? 0) <= $0.estimate! }.count
                let est = boxed.map { $0.estimate! }.reduce(0, +), spent = boxed.map { $0.spent ?? 0 }.reduce(0, +)
                out.append(Line(icon: "stopwatch", color: .teal,
                                text: "Time boxing: \(within) of \(boxed.count) tasks finished within the estimate (estimated \(formatHM(est)), took \(formatHM(spent)))"))
            }
        }
        return out
    }

    private var comingUp: [Line] {
        var out: [Line] = []
        let from = max(week.end, Date())
        let soon = DateInterval(start: from, end: cal.date(byAdding: .day, value: 14, to: from)!)
        for e in store.exams.filter({ soon.includes($0.date) }).sorted(by: { $0.date < $1.date }) {
            let p = store.plan(e)
            out.append(Line(icon: "graduationcap.fill", color: .red,
                            text: "\(e.displayTitle) – \(countdownText(p.daysLeft).lowercased()) (\(e.date.formatted(date: .abbreviated, time: .omitted))), "
                                + (p.remainingHours > 0 ? "\(formatHM(Int(p.remainingHours * 3600))) of study left" : "study target reached")))
        }
        let next7 = DateInterval(start: from, end: cal.date(byAdding: .day, value: 7, to: from)!)
        let dueTasks = store.tasks.filter { !$0.done && next7.includes($0.deadline) }.count
        if dueTasks > 0 { out.append(Line(icon: "list.bullet.clipboard", color: .blue, text: "\(dueTasks) task\(dueTasks == 1 ? "" : "s") due in the next 7 days")) }
        var eventCount = 0
        var d = cal.startOfDay(for: from)
        while d < next7.end {
            eventCount += store.events.compactMap { $0.occurrence(on: d) }.filter { $0.start >= from }.count
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        if eventCount > 0 { out.append(Line(icon: "calendar", color: .blue, text: "\(eventCount) event\(eventCount == 1 ? "" : "s") in the next 7 days")) }
        return out
    }
}

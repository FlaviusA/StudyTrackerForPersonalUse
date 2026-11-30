import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum CSV {
    static func escape(_ s: String) -> String {
        s.contains(where: { [",", "\"", "\n", "\r"].contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    static func save(name: String, rows: [[String]]) {
        let text = "\u{FEFF}" + rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = name
        panel.message = "Export as CSV"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try text.write(to: url, atomically: true, encoding: .utf8) }
        catch { NSAlert(error: error).runModal() }
    }

    static func day(_ d: Date) -> String { fmt("yyyy-MM-dd").string(from: d) }
    static func time(_ d: Date) -> String { fmt("HH:mm").string(from: d) }
    static func month(_ d: Date) -> String { fmt("yyyy-MM").string(from: d) }
    private static func fmt(_ f: String) -> DateFormatter {
        let df = DateFormatter(); df.dateFormat = f; return df
    }
    static func minutes(_ s: Int) -> String { String(format: "%.2f", Double(s) / 60) }
}

struct ExportMenu: View {
    @EnvironmentObject var store: Store
    private let cal = Calendar.current

    var body: some View {
        Menu {
            Button("Daily summary") { daily() }
            Button("Monthly summary") { monthly() }
            Divider()
            Button("Study sessions") { sessions() }
            Button("Wasted time entries") { waste() }
            Button("Attendance") { attendance() }
            Button("Sport activities") { sport() }
        } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
        .help("Export your data as a CSV file")
    }

    private func daily() {
        var studied: [Date: Int] = [:], wasted: [Date: Int] = [:]
        for s in store.sessions { studied[cal.startOfDay(for: s.date), default: 0] += s.seconds }
        for w in store.waste { wasted[cal.startOfDay(for: w.date), default: 0] += w.seconds }
        let days = Set(studied.keys).union(wasted.keys).sorted()
        var rows = [["date", "studied_seconds", "studied_minutes", "wasted_seconds", "wasted_minutes"]]
        for d in days {
            let a = studied[d] ?? 0, b = wasted[d] ?? 0
            rows.append([CSV.day(d), "\(a)", CSV.minutes(a), "\(b)", CSV.minutes(b)])
        }
        CSV.save(name: "daily-summary.csv", rows: rows)
    }

    private func monthly() {
        struct M { var studied = 0, wasted = 0, sessions = 0, days = Set<Date>() }
        var months: [String: M] = [:]
        for s in store.sessions {
            let k = CSV.month(s.date)
            months[k, default: M()].studied += s.seconds
            months[k, default: M()].sessions += 1
            months[k, default: M()].days.insert(cal.startOfDay(for: s.date))
        }
        for w in store.waste { months[CSV.month(w.date), default: M()].wasted += w.seconds }
        var rows = [["month", "studied_seconds", "studied_minutes", "sessions", "days_studied", "wasted_seconds", "wasted_minutes"]]
        for k in months.keys.sorted() {
            let m = months[k]!
            rows.append([k, "\(m.studied)", CSV.minutes(m.studied), "\(m.sessions)", "\(m.days.count)",
                         "\(m.wasted)", CSV.minutes(m.wasted)])
        }
        CSV.save(name: "monthly-summary.csv", rows: rows)
    }

    private func sessions() {
        var rows = [["date", "start_time", "subject", "duration_seconds", "duration_minutes", "notes"]]
        for s in store.sessions.sorted(by: { $0.date < $1.date }) {
            rows.append([CSV.day(s.date), CSV.time(s.date), s.subject, "\(s.seconds)", CSV.minutes(s.seconds), s.notes])
        }
        CSV.save(name: "study-sessions.csv", rows: rows)
    }

    private func waste() {
        var rows = [["date", "time", "app", "duration_seconds", "duration_minutes", "note"]]
        for w in store.waste.sorted(by: { $0.date < $1.date }) {
            rows.append([CSV.day(w.date), CSV.time(w.date), w.app, "\(w.seconds)", CSV.minutes(w.seconds), w.note])
        }
        CSV.save(name: "wasted-time.csv", rows: rows)
    }

    private func sport() {
        var rows = [["date", "time", "activity", "sport", "reps", "duration_seconds", "distance_km", "note"]]
        for a in store.activities.sorted(by: { $0.date < $1.date }) {
            rows.append([CSV.day(a.date), CSV.time(a.date), a.kind.title, a.sport ?? "",
                         a.reps.map(String.init) ?? "", a.seconds.map(String.init) ?? "",
                         a.km.map { String(format: "%.2f", $0) } ?? "", a.note])
        }
        CSV.save(name: "sport-activities.csv", rows: rows)
    }

    private func attendance() {
        var rows = [["subject", "attended", "missed", "still_to_come", "required", "total_classes", "minimum_reached", "status"]]
        for c in store.courses {
            rows.append([c.name, "\(c.attended)", "\(c.missedCount)", "\(c.upcoming)", "\(c.required)", "\(c.checks.count)",
                         c.reached ? "yes" : "no", c.outlook.text])
        }
        CSV.save(name: "attendance.csv", rows: rows)
    }
}

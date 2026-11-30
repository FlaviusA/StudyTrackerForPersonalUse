import Foundation
import EventKit
import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// An event read from Apple Calendar or an .ics file, before it's merged into the app.
struct ImportedEvent {
    var key: String
    var title: String
    var start: Date
    var end: Date?
    var allDay: Bool
    var notes: String
    var recurrence: Recurrence?
    var skipped: [String]
    var source: String
}

extension Store {
    /// Adds new imported events and updates ones imported before (matched by key).
    /// Events the user deleted after an import are skipped. Local Reminders/task links are kept.
    func upsertImported(_ items: [ImportedEvent]) -> (added: Int, updated: Int) {
        let ignored = Set(ignoredImports)
        var list = events
        var added = 0, updated = 0
        for item in items where !ignored.contains(item.key) {
            if let i = list.firstIndex(where: { $0.importKey == item.key }) {
                var e = list[i]
                let before = e
                e.title = item.title; e.start = item.start; e.end = item.end; e.allDay = item.allDay
                e.notes = item.notes; e.recurrence = item.recurrence; e.skipped = item.skipped.isEmpty ? nil : item.skipped
                e.source = item.source
                if e != before { list[i] = e; updated += 1 }
            } else {
                list.append(CalendarEvent(title: item.title, start: item.start, end: item.end, allDay: item.allDay,
                                          notes: item.notes, recurrence: item.recurrence,
                                          skipped: item.skipped.isEmpty ? nil : item.skipped,
                                          importKey: item.key, source: item.source))
                added += 1
            }
        }
        if added + updated > 0 { events = list }
        return (added, updated)
    }
}

// MARK: - .ics (iCalendar) — Google Calendar export / secret iCal link

enum ICSParser {
    /// Parses VEVENTs. Repeat rules the app supports are kept; others import as their first date (noted in the notes).
    static func parse(_ text: String, source: String) -> [ImportedEvent] {
        // Unfold continuation lines (lines starting with a space or tab belong to the previous line).
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !lines.isEmpty {
                lines[lines.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                lines.append(raw)
            }
        }

        var out: [ImportedEvent] = []
        var overrides: [(uid: String, day: String)] = []
        var props: [(name: String, params: [String: String], value: String)]? = nil
        for line in lines {
            if line == "BEGIN:VEVENT" { props = []; continue }
            if line == "END:VEVENT" {
                if let p = props, let (event, overrideOf) = makeEvent(p, source: source) {
                    out.append(event)
                    if let o = overrideOf { overrides.append(o) }
                }
                props = nil; continue
            }
            if props != nil, let prop = parseLine(line) { props!.append(prop) }
        }
        // A changed single occurrence (RECURRENCE-ID) replaces that day of its series.
        for o in overrides {
            if let i = out.firstIndex(where: { $0.key == "ics:\(o.uid)" }) { out[i].skipped.append(o.day) }
        }
        return out
    }

    private static func parseLine(_ line: String) -> (name: String, params: [String: String], value: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let head = line[..<colon], value = String(line[line.index(after: colon)...])
        var parts = head.split(separator: ";").map(String.init)
        guard !parts.isEmpty else { return nil }
        let name = parts.removeFirst().uppercased()
        var params: [String: String] = [:]
        for p in parts {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return (name, params, value)
    }

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// "20261201" (all-day), "20261201T090000Z" (UTC), "20261201T090000" with TZID or floating (local time).
    static func parseDate(_ value: String, params: [String: String]) -> (date: Date, allDay: Bool)? {
        let v = value.trimmingCharacters(in: .whitespaces)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        if params["VALUE"] == "DATE" || v.count == 8 {
            f.dateFormat = "yyyyMMdd"
            f.timeZone = .current
            return f.date(from: String(v.prefix(8))).map { ($0, true) }
        }
        if v.hasSuffix("Z") {
            f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            f.timeZone = TimeZone(identifier: "UTC")
        } else {
            f.dateFormat = "yyyyMMdd'T'HHmmss"
            f.timeZone = params["TZID"].flatMap(TimeZone.init(identifier:)) ?? .current
        }
        return f.date(from: v).map { ($0, false) }
    }

    private static func makeEvent(_ props: [(name: String, params: [String: String], value: String)],
                                  source: String) -> (ImportedEvent, (uid: String, day: String)?)? {
        func first(_ n: String) -> (params: [String: String], value: String)? {
            props.first { $0.name == n }.map { ($0.params, $0.value) }
        }
        guard let s = first("DTSTART"), let (start, allDay) = parseDate(s.value, params: s.params) else { return nil }
        if first("STATUS")?.value.uppercased() == "CANCELLED" { return nil }
        let uid = first("UID")?.value ?? UUID().uuidString
        var title = unescape(first("SUMMARY")?.value ?? "(No title)")
        if title.isEmpty { title = "(No title)" }
        var notes = unescape(first("DESCRIPTION")?.value ?? "")
        if let loc = first("LOCATION")?.value, !loc.isEmpty { notes = (notes.isEmpty ? "" : notes + "\n") + "📍 " + unescape(loc) }

        var end: Date? = nil
        if !allDay {
            if let e = first("DTEND"), let (d, _) = parseDate(e.value, params: e.params), d > start { end = d }
        }

        // Changed single occurrence of a repeating event.
        if let rid = first("RECURRENCE-ID"), let (orig, _) = parseDate(rid.value, params: rid.params) {
            let event = ImportedEvent(key: "ics:\(uid)@\(Int(orig.timeIntervalSince1970))", title: title, start: start, end: end,
                                      allDay: allDay, notes: notes, recurrence: nil, skipped: [], source: source)
            return (event, (uid, dayKey(orig)))
        }

        var recurrence: Recurrence? = nil
        if let rrule = first("RRULE")?.value {
            recurrence = mapRule(rrule, start: start)
            if recurrence == nil { notes = (notes.isEmpty ? "" : notes + "\n") + "(Repeats in \(source) with a pattern this app doesn't support – only the first date was imported.)" }
        }
        var skipped: [String] = []
        for ex in props where ex.name == "EXDATE" {
            for part in ex.value.split(separator: ",") {
                if let (d, _) = parseDate(String(part), params: ex.params) { skipped.append(dayKey(d)) }
            }
        }
        return (ImportedEvent(key: "ics:\(uid)", title: title, start: start, end: end, allDay: allDay, notes: notes,
                              recurrence: recurrence, skipped: skipped, source: source), nil)
    }

    /// Maps an RRULE to the app's repeat options, or nil when it doesn't fit.
    static func mapRule(_ rule: String, start: Date) -> Recurrence? {
        var r: [String: String] = [:]
        for part in rule.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { r[kv[0].uppercased()] = kv[1].uppercased() }
        }
        let interval = Int(r["INTERVAL"] ?? "1") ?? 1
        let byDay = r["BYDAY"].map { Set($0.split(separator: ",").map(String.init)) }
        let cal = Calendar.current
        let startDay = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"][cal.component(.weekday, from: start) - 1]
        let freq: RepeatFrequency?
        switch (r["FREQ"], interval) {
        case ("DAILY", 1): freq = byDay == nil ? .daily : (byDay == ["MO", "TU", "WE", "TH", "FR"] ? .weekdays : nil)
        case ("WEEKLY", 1):
            if byDay == ["MO", "TU", "WE", "TH", "FR"] { freq = .weekdays }
            else { freq = (byDay == nil || byDay == [startDay]) ? .weekly : nil }
        case ("WEEKLY", 2): freq = (byDay == nil || byDay == [startDay]) ? .biweekly : nil
        case ("MONTHLY", 1): freq = (r["BYDAY"] == nil && r["BYSETPOS"] == nil) ? .monthly : nil
        case ("YEARLY", 1): freq = (r["BYDAY"] == nil) ? .yearly : nil
        default: freq = nil
        }
        guard let freq else { return nil }
        var rec = Recurrence(frequency: freq)
        if let until = r["UNTIL"], let (d, _) = parseDate(until, params: [:]) {
            rec.until = d
        } else if let count = r["COUNT"].flatMap(Int.init), count > 0 {
            // Turn "COUNT=n" into an end date: the day of the n-th occurrence.
            var d = cal.startOfDay(for: start), n = 0
            for _ in 0..<3000 {
                if rec.occurs(on: d, start: start) { n += 1; if n == count { break } }
                d = cal.date(byAdding: .day, value: 1, to: d)!
            }
            rec.until = d
        }
        return rec
    }

    /// Downloads a calendar link (webcal:// is treated as https://).
    static func fetch(_ link: String) async throws -> String {
        var s = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("webcal://") { s = "https://" + s.dropFirst("webcal://".count) }
        guard let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
        guard let text = String(data: data, encoding: .utf8), text.contains("BEGIN:VCALENDAR") else {
            throw NSError(domain: "ICS", code: 1, userInfo: [NSLocalizedDescriptionKey: "That link didn't return a calendar (.ics)."])
        }
        return text
    }
}

// MARK: - Apple Calendar (includes Google/Outlook accounts added in System Settings → Internet Accounts)

@MainActor
final class AppleCalendarImporter {
    static let shared = AppleCalendarImporter()
    private let store = EKEventStore()

    struct CalendarInfo: Identifiable, Hashable {
        let id: String, title: String, account: String, color: CGColor
    }

    func requestAccess() async -> Bool {
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    func calendars() -> [CalendarInfo] {
        store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title, color: $0.cgColor) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// Each occurrence becomes its own event (Calendar has already applied any changes to single occurrences).
    func fetch(calendarIDs: Set<String>, from: Date, to: Date) -> [ImportedEvent] {
        let cals = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: cals)
        return store.events(matching: predicate).map { e in
            let base = e.calendarItemExternalIdentifier ?? e.calendarItemIdentifier
            var notes = e.notes ?? ""
            if let loc = e.location, !loc.isEmpty { notes = (notes.isEmpty ? "" : notes + "\n") + "📍 " + loc }
            return ImportedEvent(key: "apple:\(base)@\(Int((e.occurrenceDate ?? e.startDate).timeIntervalSince1970))",
                                 title: (e.title?.isEmpty == false ? e.title! : "(No title)"),
                                 start: e.startDate, end: e.isAllDay ? nil : e.endDate, allDay: e.isAllDay,
                                 notes: notes, recurrence: nil, skipped: [],
                                 source: "\(e.calendar.source.title) · \(e.calendar.title)")
        }
    }
}

// MARK: - Import window

struct CalendarImportSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var access: Bool?
    @State private var calendars: [AppleCalendarImporter.CalendarInfo] = []
    @AppStorage("import.calendars") private var chosenRaw = ""
    @AppStorage("import.monthsBack") private var monthsBack = 1
    @AppStorage("import.monthsAhead") private var monthsAhead = 6
    @AppStorage("import.icsLink") private var link = ""
    @State private var working = false
    @State private var result: String?

    private var chosen: Set<String> {
        get { Set(chosenRaw.split(separator: "|").map(String.init)) }
    }
    private func setChosen(_ s: Set<String>) { chosenRaw = s.sorted().joined(separator: "|") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import events").font(.title2.bold())
            Picker("", selection: $tab) {
                Text("Apple Calendar").tag(0)
                Text("Google Calendar").tag(1)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()

            if tab == 0 { appleTab } else { googleTab }

            if let result { Text(result).font(.callout).foregroundStyle(result.hasPrefix("⚠️") ? .orange : .green) }
            HStack {
                Text("Importing again updates events instead of duplicating them. Events you delete here stay deleted.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .task { await loadCalendars() }
    }

    // Apple Calendar

    private var appleTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch access {
            case nil:
                ProgressView("Asking for calendar access…")
            case false?:
                Text("levelUpYourLife isn't allowed to read your calendars. Turn it on in System Settings → Privacy & Security → Calendars, then reopen this window.")
                    .foregroundStyle(.orange)
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                }
            case true?:
                Text("Choose calendars (Google, Outlook and iCloud calendars added to your Mac appear here too):")
                    .font(.callout)
                List {
                    ForEach(Dictionary(grouping: calendars, by: \.account).keys.sorted(), id: \.self) { account in
                        Section(account) {
                            ForEach(calendars.filter { $0.account == account }) { c in
                                Toggle(isOn: Binding(get: { chosen.contains(c.id) },
                                                     set: { on in var s = chosen; if on { s.insert(c.id) } else { s.remove(c.id) }; setChosen(s) })) {
                                    HStack {
                                        Circle().fill(Color(cgColor: c.color)).frame(width: 10, height: 10)
                                        Text(c.title)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
                .frame(minHeight: 180)
                HStack {
                    Picker("From", selection: $monthsBack) {
                        Text("today").tag(0); Text("1 month ago").tag(1); Text("3 months ago").tag(3)
                    }.fixedSize()
                    Picker("until", selection: $monthsAhead) {
                        Text("1 month ahead").tag(1); Text("3 months ahead").tag(3)
                        Text("6 months ahead").tag(6); Text("12 months ahead").tag(12)
                    }.fixedSize()
                    Spacer()
                    Button("Import") { importApple() }
                        .buttonStyle(.borderedProminent)
                        .disabled(chosen.isEmpty || working)
                }
            }
        }
    }

    private func loadCalendars() async {
        let ok = await AppleCalendarImporter.shared.requestAccess()
        access = ok
        if ok { calendars = AppleCalendarImporter.shared.calendars() }
    }

    private func importApple() {
        let cal = Calendar.current
        let from = cal.date(byAdding: .month, value: -monthsBack, to: cal.startOfDay(for: Date()))!
        let to = cal.date(byAdding: .month, value: monthsAhead, to: cal.startOfDay(for: Date()))!
        let items = AppleCalendarImporter.shared.fetch(calendarIDs: chosen, from: from, to: to)
        let r = store.upsertImported(items)
        result = "Imported from Apple Calendar: \(r.added) new, \(r.updated) updated (\(items.count) events found)."
    }

    // Google Calendar

    private var googleTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Easiest: add your Google account to the Mac", systemImage: "star.fill").font(.headline)
                    Text("System Settings → Internet Accounts → Add Account → Google, and turn on Calendars. Your Google calendars then show up in the Apple Calendar tab, with all their events.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("Open Internet Accounts") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
                        }
                        Button("Go to Apple Calendar tab") { tab = 0 }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(4)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Or: use a calendar link or .ics file", systemImage: "link").font(.headline)
                    Text("In Google Calendar (web): Settings → your calendar → Integrate calendar → copy “Secret address in iCal format”. Or export calendars as .ics (Settings → Import & export).")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        TextField("https://calendar.google.com/calendar/ical/…/basic.ics", text: $link)
                            .textFieldStyle(.roundedBorder)
                        Button("Import link") { importLink() }
                            .buttonStyle(.borderedProminent)
                            .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty || working)
                    }
                    Button("Choose .ics file…") { importFile() }.disabled(working)
                    Text("The link is remembered here, so you can re-import with one click. Keep it private – anyone with it can see that calendar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(4)
            }
            Spacer(minLength: 0)
        }
    }

    private func importLink() {
        working = true
        Task { @MainActor in
            defer { working = false }
            do {
                let text = try await ICSParser.fetch(link)
                finishICS(text, source: "Google Calendar")
            } catch {
                result = "⚠️ Couldn't import the link: \(error.localizedDescription)"
            }
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data]
        panel.allowsMultipleSelection = true
        panel.message = "Choose .ics calendar files (e.g. exported from Google Calendar)"
        guard panel.runModal() == .OK else { return }
        var total: [ImportedEvent] = []
        for url in panel.urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8), text.contains("BEGIN:VCALENDAR") else {
                result = "⚠️ \(url.lastPathComponent) isn't a calendar file."; return
            }
            total += ICSParser.parse(text, source: "Calendar file · \(url.deletingPathExtension().lastPathComponent)")
        }
        let r = store.upsertImported(total)
        result = "Imported from file: \(r.added) new, \(r.updated) updated (\(total.count) events found)."
    }

    private func finishICS(_ text: String, source: String) {
        let items = ICSParser.parse(text, source: source)
        let r = store.upsertImported(items)
        result = "Imported from Google Calendar: \(r.added) new, \(r.updated) updated (\(items.count) events found)."
    }
}

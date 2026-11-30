import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers

struct TimeAuditView: View {
    @EnvironmentObject var store: Store
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    @AppStorage("audit.goalHours") private var goalHours = 7
    @State private var weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start

    @State private var date = Date()
    @State private var app = "Instagram"
    @State private var seconds = 1800
    @State private var note = ""
    @State private var importDay = Date()
    @State private var reading = false
    @State private var found: [ScreenshotImport.Found] = []
    @State private var showImport = false
    @State private var importMessage: String?

    private let cal = Calendar.current
    private let presets = ["Instagram", "TikTok", "YouTube", "X / Twitter", "Reddit", "Facebook",
                           "Snapchat", "Netflix", "Games", "Other"]

    private var weekEnd: Date { cal.date(byAdding: .day, value: 7, to: weekStart)! }
    private func entries(from s: Date, to e: Date) -> [WasteEntry] {
        store.waste.filter { $0.date >= s && $0.date < e }
    }
    private var weekEntries: [WasteEntry] { entries(from: weekStart, to: weekEnd).sorted { $0.date > $1.date } }
    @AppStorage("sort.audit") private var sort: ListSort = .date
    private var listedEntries: [WasteEntry] {
        switch sort {
        case .date: return weekEntries
        case .name: return weekEntries.sorted {
            let c = $0.app.localizedCaseInsensitiveCompare($1.app)
            return c == .orderedSame ? $0.date > $1.date : c == .orderedAscending
        }
        case .none: return entries(from: weekStart, to: weekEnd)
        }
    }
    private var prevEntries: [WasteEntry] {
        entries(from: cal.date(byAdding: .day, value: -7, to: weekStart)!, to: weekStart)
    }
    private var total: Int { weekEntries.map(\.seconds).reduce(0, +) }
    private var prevTotal: Int { prevEntries.map(\.seconds).reduce(0, +) }
    private var studied: Int {
        store.sessions.filter { $0.date >= weekStart && $0.date < weekEnd }.map(\.seconds).reduce(0, +)
    }
    private var byApp: [(name: String, seconds: Int)] {
        Dictionary(grouping: weekEntries, by: \.app)
            .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }
            .sorted { $0.seconds > $1.seconds }
    }
    private var byDay: [(day: Date, hours: Double)] {
        (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: weekStart)!
            let m = weekEntries.filter { cal.isDate($0.date, inSameDayAs: d) }.map(\.seconds).reduce(0, +)
            return (d, unit.chartValue(m))
        }
    }
    private var weekTitle: String {
        let last = cal.date(byAdding: .day, value: 6, to: weekStart)!
        return "\(weekStart.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated).year()))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    Text(weekTitle).font(.title2.bold()).frame(minWidth: 220)
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    Spacer()
                    Button("This week") { weekStart = cal.dateInterval(of: .weekOfYear, for: Date())!.start }
                }

                importCard

                addForm

                HStack(spacing: 12) {
                    card("Wasted this week", unit.format(total))
                    card("Vs previous week", deltaText)
                    card("Studied this week", unit.format(studied))
                    card("Wasted per hour studied", studied == 0 ? "–" : unit.format(total * 3600 / studied))
                }

                goalSection

                if weekEntries.isEmpty {
                    Text("Nothing logged for this week.").foregroundStyle(.secondary)
                } else {
                    Text("By day (\(unit.axisName))").font(.headline)
                    Chart(byDay, id: \.day) { d in
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("Hours", d.hours))
                            .foregroundStyle(.orange)
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                    .frame(height: 160)

                    Text("By app").font(.headline)
                    Chart(byApp, id: \.name) { a in
                        BarMark(x: .value("Hours", unit.chartValue(a.seconds)), y: .value("App", a.name))
                            .foregroundStyle(.orange)
                            .annotation(position: .trailing) { Text(unit.format(a.seconds)).font(.caption) }
                    }
                    .frame(height: CGFloat(max(byApp.count, 1)) * 36 + 20)

                    Text("Entries").font(.headline)
                    ForEach(listedEntries) { e in entryRow(e) }
                }
            }
            .padding()
        }
        .navigationTitle("Time Audit")
        .toolbar { ToolbarItemGroup { UnitPicker(); SortMenu(sort: $sort, nameLabel: "App name"); ExportMenu() } }
    }

    private var deltaText: String {
        if prevTotal == 0 && total == 0 { return "–" }
        let d = total - prevTotal
        if d == 0 { return "Same" }
        return (d > 0 ? "▲ " : "▼ ") + unit.format(abs(d))
    }

    private var goalSection: some View {
        let goal = goalHours * 3600
        let over = total > goal
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Weekly limit").font(.headline)
                Spacer()
                Stepper("\(goalHours) h", value: $goalHours, in: 0...80).fixedSize()
            }
            ProgressView(value: Double(min(total, max(goal, 1))), total: Double(max(goal, 1)))
                .tint(over ? .red : .green)
            Text(over ? "Over your limit by \(unit.format(total - goal))."
                      : "\(unit.format(goal - total)) left before you hit your limit.")
                .font(.caption).foregroundStyle(over ? .red : .secondary)
        }
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var importCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                (Text("Import from Screen Time screenshot").font(.headline)
                 + Text("  (experimental – might not work as intended)").font(.caption).foregroundColor(.red))
                Text("Drop a screenshot of Screen Time here (Mac or iPhone), paste one, or choose a file. Instagram, TikTok and Facebook times are read from it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if reading { ProgressView().controlSize(.small) }
            DatePicker("Day", selection: $importDay, displayedComponents: .date).fixedSize()
            Button { if let img = ScreenshotImport.cgImageFromPasteboard() { read(img) } else {
                importMessage = "The clipboard has no image. Copy a screenshot first (⌃⇧⌘4)." } } label: {
                Label("Paste", systemImage: "doc.on.clipboard")
            }
            Button { chooseFile() } label: { Label("Choose…", systemImage: "photo") }
                .buttonStyle(.borderedProminent)
        }
        .disabled(reading)
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, let img = ScreenshotImport.cgImage(from: url) else { return false }
            read(img); return true
        }
        .sheet(isPresented: $showImport) { importSheet }
        .alert(importMessage ?? "", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var importSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Found in screenshot").font(.title2.bold())
            DatePicker("Day", selection: $importDay, displayedComponents: .date).fixedSize()
            ForEach($found) { $f in
                HStack {
                    Toggle(f.app, isOn: $f.include).toggleStyle(.checkbox).frame(width: 120, alignment: .leading)
                    DurationPicker(seconds: $f.seconds, showSeconds: false).disabled(!f.include)
                }
            }
            Text("Importing the same day again replaces these entries instead of adding duplicates.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { showImport = false }
                Button("Import") { importFound() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return)
                    .disabled(!found.contains { $0.include && $0.seconds > 0 })
            }
        }
        .padding(20).frame(width: 440)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a Screen Time screenshot"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let img = ScreenshotImport.cgImage(from: url) else { importMessage = "Couldn't open that image."; return }
        read(img)
    }

    private func read(_ img: CGImage) {
        reading = true
        Task.detached {
            let result = Result { try ScreenshotImport.recognize(img) }
            await MainActor.run {
                reading = false
                switch result {
                case .failure(let e): importMessage = "Couldn't read the screenshot: \(e.localizedDescription)"
                case .success(let items) where items.isEmpty:
                    importMessage = "No Instagram, TikTok or Facebook times found in that screenshot. Make sure the app list with times is visible."
                case .success(let items):
                    found = items; showImport = true
                }
            }
        }
    }

    private func importFound() {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let day = cal.startOfDay(for: importDay)
        let items = found.filter { $0.include && $0.seconds > 0 }.map {
            (key: "shot:\($0.app):\(df.string(from: day))", app: $0.app, start: day, seconds: $0.seconds)
        }
        let r = store.upsertSynced(items)
        showImport = false
        weekStart = cal.dateInterval(of: .weekOfYear, for: day)!.start
        importMessage = "Imported: \(r.added) new, \(r.updated) updated."
    }

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Log time wasted").font(.headline)
            HStack {
                DatePicker("When", selection: $date, displayedComponents: [.date, .hourAndMinute]).fixedSize()
                TextField("App / site", text: $app).textFieldStyle(.roundedBorder)
                Menu {
                    ForEach(presets, id: \.self) { p in Button(p) { app = p } }
                } label: { Image(systemName: "list.bullet") }
                .menuStyle(.borderlessButton).frame(width: 30)
            }
            HStack {
                DurationPicker(seconds: $seconds)
                TextField("Note (optional)", text: $note).textFieldStyle(.roundedBorder)
                Button("Add") {
                    store.waste.append(WasteEntry(date: date,
                                                  app: app.trimmingCharacters(in: .whitespaces),
                                                  seconds: seconds, note: note))
                    note = ""
                    if date < weekStart || date >= weekEnd {
                        weekStart = cal.dateInterval(of: .weekOfYear, for: date)!.start
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(app.trimmingCharacters(in: .whitespaces).isEmpty || seconds == 0)
            }
        }
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func entryRow(_ e: WasteEntry) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(e.app).font(.headline)
                Text(e.date.formatted(date: .abbreviated, time: .shortened) + (e.note.isEmpty ? "" : " · \(e.note)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(unit.format(e.seconds)).monospacedDigit()
            Button(role: .destructive) { store.waste.removeAll { $0.id == e.id } } label: {
                Image(systemName: "trash")
            }.buttonStyle(.borderless)
        }
        .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func shift(_ n: Int) { weekStart = cal.date(byAdding: .weekOfYear, value: n, to: weekStart)! }

    private func card(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).lineLimit(1)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}

import SwiftUI
import Charts
import UniformTypeIdentifiers

// MARK: - Shared bits

private func row(_ title: String, _ value: String, _ color: Color = .primary) -> some View {
    HStack {
        Text(title)
        Spacer()
        Text(value).bold().foregroundStyle(color).monospacedDigit()
    }
}

/// Hours + minutes (+ optional seconds) entry with number pads.
struct MobileDuration: View {
    @Binding var seconds: Int
    var showSeconds = false

    private func part(_ get: @escaping () -> Int, _ set: @escaping (Int) -> Void, _ unit: String) -> some View {
        HStack(spacing: 4) {
            TextField("0", value: Binding(get: get, set: set), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 44)
                .textFieldStyle(.roundedBorder)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            part({ seconds / 3600 }, { seconds = min(max($0, 0), 99) * 3600 + seconds % 3600 }, "h")
            part({ (seconds % 3600) / 60 }, { seconds = (seconds / 3600) * 3600 + min(max($0, 0), 59) * 60 + seconds % 60 }, "min")
            if showSeconds {
                part({ seconds % 60 }, { seconds = (seconds / 60) * 60 + min(max($0, 0), 59) }, "s")
            }
        }
    }
}

private struct NotLinkedNote: View {
    @EnvironmentObject var sync: MobileSync
    var body: some View {
        if !sync.linked {
            Section {
                Label("Not linked to your Mac yet. Open the Sync tab to link your iCloud folder.", systemImage: "icloud.slash")
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - Today

struct TodayTab: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: MobileSync

    var body: some View {
        let total = store.xp().total
        let xp = max(total, 0)
        let lv = Levels.level(for: xp)
        let lo = Levels.threshold(lv), hi = Levels.threshold(lv + 1)
        let today = store.interval(.day)
        NavigationStack {
            List {
                NotLinkedNote()
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Level \(lv)").font(.title.bold())
                            Text(Levels.title(lv)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(total.rounded())) XP").bold().monospacedDigit()
                                .foregroundStyle(total < 0 ? Color.red : Color.primary)
                        }
                        ProgressView(value: xp - lo, total: hi - lo).tint(.yellow)
                        Text("\(Int(hi - xp)) XP to level \(lv + 1) · this week +\(Int(store.xp(in: store.interval(.week)).total)) XP")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Today") {
                    row("Studied", formatHM(Int(store.value(.studyTime, in: today) * 3600)), .green)
                    row("Wasted", formatHM(Int(store.value(.wastedLimit, in: today) * 3600)), .red)
                    row("Activities", "\(Int(store.value(.workouts, in: today)))", .orange)
                    row("Tasks due today", "\(store.tasks.filter { !$0.done && Calendar.current.isDateInToday($0.deadline) }.count)", .blue)
                }
                if !store.goals.isEmpty {
                    Section("Goals") {
                        ForEach(store.goals) { g in
                            let p = store.progress(g)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(g.period.title) · \(g.metric.title)").font(.subheadline)
                                    Spacer()
                                    Text("\(formatGoalNumber(p.value)) / \(formatGoalNumber(g.target)) \(g.metric.unit)")
                                        .font(.caption).monospacedDigit()
                                }
                                ProgressView(value: min(p.fraction, 1)).tint(p.over ? .red : (p.done ? .green : .accentColor))
                            }
                        }
                    }
                }
                let exams = store.upcomingExams.prefix(3)
                if !exams.isEmpty {
                    Section("Exams") {
                        ForEach(Array(exams)) { e in
                            let p = store.plan(e)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(e.displayTitle).bold()
                                    Spacer()
                                    Text(countdownText(p.daysLeft)).bold().foregroundStyle(p.daysLeft <= 3 ? .red : .primary)
                                }
                                ProgressView(value: min(p.fraction, 1)).tint(p.onTrack ? .green : .orange)
                                Text(p.remainingHours == 0 ? "Study target reached"
                                     : "Studied \(formatHM(Int(p.studiedHours * 3600))) of \(formatGoalNumber(e.targetHours)) h"
                                       + (p.perDay.map { " · \(formatHM(Int(($0 * 3600).rounded(.up)))) a day" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .refreshable { sync.refresh() }
            .navigationTitle("Today")
        }
    }
}

// MARK: - Stats

struct MobileStatsTab: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: MobileSync
    @State private var period: GoalPeriod = .week
    private let cal = Calendar.current

    var body: some View {
        let range = store.interval(period)
        let prevRange = DateInterval(start: cal.date(byAdding: period.component, value: -1, to: range.start)!, end: range.start)
        let study = store.value(.studyTime, in: range), prevStudy = store.value(.studyTime, in: prevRange)
        let wasted = store.value(.wastedLimit, in: range)
        let days = (0..<(cal.dateComponents([.day], from: range.start, to: range.end).day ?? 7)).map {
            cal.date(byAdding: .day, value: $0, to: range.start)!
        }
        let subjects = Dictionary(grouping: store.sessions.filter { range.includes($0.date) }, by: \.subject)
            .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }.sorted { $0.seconds > $1.seconds }
        let apps = Dictionary(grouping: store.waste.filter { range.includes($0.date) }, by: \.app)
            .map { (name: $0.key, seconds: $0.value.map(\.seconds).reduce(0, +)) }.sorted { $0.seconds > $1.seconds }

        NavigationStack {
            List {
                NotLinkedNote()
                Picker("Period", selection: $period) {
                    Text("Today").tag(GoalPeriod.day)
                    Text("Week").tag(GoalPeriod.week)
                    Text("Month").tag(GoalPeriod.month)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                Section("Study") {
                    row("Studied", formatHM(Int(study * 3600)), .green)
                    let diff = study - prevStudy
                    row("vs previous \(period == .day ? "day" : period == .week ? "week" : "month")",
                        (diff >= 0 ? "▲ " : "▼ ") + formatHM(Int(abs(diff) * 3600)), diff >= 0 ? .green : .red)
                    if period != .day {
                        Chart(days, id: \.self) { d in
                            BarMark(x: .value("Day", d, unit: .day),
                                    y: .value("Hours", store.value(.studyTime, in: DateInterval(start: d, duration: 86400))))
                                .foregroundStyle(.green)
                        }
                        .frame(height: 150)
                    }
                    ForEach(subjects, id: \.name) { s in row(s.name, formatHM(s.seconds)) }
                }
                Section("Wasted time") {
                    row("Wasted", formatHM(Int(wasted * 3600)), .red)
                    ForEach(apps, id: \.name) { a in row(a.name, formatHM(a.seconds)) }
                }
                Section("Sport") {
                    ForEach(ActivityKind.allCases) { k in
                        let v = store.activities.filter { $0.kind == k && range.includes($0.date) }.map(\.metric).reduce(0, +)
                        row(k.title, k.formatTotal(v), k.color)
                    }
                }
            }
            .refreshable { sync.refresh() }
            .navigationTitle("Stats")
        }
    }
}

// MARK: - Log

struct LogTab: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: MobileSync

    enum Kind: String, CaseIterable, Identifiable { case study = "Study", sport = "Sport", wasted = "Wasted"; var id: String { rawValue } }
    @State private var kind: Kind = .study
    @State private var date = Date()
    @State private var seconds = 3600
    @State private var subject = ""
    @State private var activity = Activity.blank(.pushups)
    @State private var app = "Instagram"
    @State private var note = ""
    @State private var saved: String?

    private let apps = ["Instagram", "TikTok", "YouTube", "X / Twitter", "Reddit", "Facebook", "Snapchat", "Netflix", "Games"]

    private var valid: Bool {
        switch kind {
        case .study: return !subject.trimmingCharacters(in: .whitespaces).isEmpty && seconds > 0
        case .sport: return activity.isValid
        case .wasted: return !app.trimmingCharacters(in: .whitespaces).isEmpty && seconds > 0
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                NotLinkedNote()
                Picker("Type", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                switch kind {
                case .study:
                    Section("Study session") {
                        HStack {
                            TextField("Subject", text: $subject)
                            if !store.knownSubjects.isEmpty {
                                Menu {
                                    ForEach(store.knownSubjects, id: \.self) { s in Button(s) { subject = s } }
                                } label: { Image(systemName: "list.bullet") }
                            }
                        }
                        DatePicker("Started", selection: $date)
                        MobileDuration(seconds: $seconds)
                        TextField("Notes (optional)", text: $note)
                    }
                case .sport:
                    Section("Activity") {
                        Picker("Activity", selection: Binding(get: { activity.kind }, set: { activity = .blank($0) })) {
                            ForEach(ActivityKind.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                        }
                        DatePicker("When", selection: $date)
                        sportFields
                        TextField("Note (optional)", text: $note)
                    }
                case .wasted:
                    Section("Time wasted") {
                        TextField("App / site", text: $app)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(apps, id: \.self) { a in
                                    Button(a) { app = a }
                                        .buttonStyle(.bordered)
                                        .tint(app == a ? .red : .gray)
                                }
                            }
                        }
                        DatePicker("When", selection: $date)
                        MobileDuration(seconds: $seconds)
                        TextField("Note (optional)", text: $note)
                    }
                }

                Section {
                    Button { save() } label: { Text("Save").bold().frame(maxWidth: .infinity) }
                        .disabled(!valid || !sync.linked)
                } footer: {
                    Text("Entries show up here right away and on your Mac within about a minute, while the Mac app is open with iCloud sync turned on.")
                }
            }
            .navigationTitle("Log")
            .alert(saved ?? "", isPresented: Binding(get: { saved != nil }, set: { if !$0 { saved = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private var sportFields: some View {
        switch activity.kind {
        case .pushups, .pullups:
            HStack {
                Text("Reps")
                Spacer()
                TextField("0", value: Binding(get: { activity.reps ?? 0 }, set: { activity.reps = max($0, 0) }), format: .number)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 70).textFieldStyle(.roundedBorder)
            }
        case .plank:
            MobileDuration(seconds: Binding(get: { activity.seconds ?? 0 }, set: { activity.seconds = $0 }), showSeconds: true)
        case .run:
            HStack {
                Text("Distance")
                Spacer()
                TextField("0", value: Binding(get: { activity.km ?? 0 }, set: { activity.km = max($0, 0) }),
                          format: .number.precision(.fractionLength(0...2)))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70).textFieldStyle(.roundedBorder)
                Text("km").foregroundStyle(.secondary)
            }
            MobileDuration(seconds: Binding(get: { activity.seconds ?? 0 }, set: { activity.seconds = $0 }), showSeconds: true)
            if let pace = activity.pace { Text("Pace: \(pace)").font(.caption).foregroundStyle(.secondary) }
        case .sport:
            TextField("Sport (e.g. Football)", text: Binding(get: { activity.sport ?? "" }, set: { activity.sport = $0 }))
            MobileDuration(seconds: Binding(get: { activity.seconds ?? 0 }, set: { activity.seconds = $0 }))
        }
    }

    private func save() {
        let entry: InboxEntry
        switch kind {
        case .study:
            entry = InboxEntry(session: StudySession(date: date, subject: subject.trimmingCharacters(in: .whitespaces),
                                                     seconds: seconds, notes: note))
        case .sport:
            var a = activity
            a.id = UUID(); a.date = date; a.note = note
            if a.kind == .sport { a.sport = a.sport?.trimmingCharacters(in: .whitespaces) }
            entry = InboxEntry(activity: a)
        case .wasted:
            entry = InboxEntry(waste: WasteEntry(date: date, app: app.trimmingCharacters(in: .whitespaces), seconds: seconds, note: note))
        }
        sync.log(entry) { ok in
            saved = ok ? "Saved: \(entry.summary)" : "Saved on this iPhone, but iCloud couldn't be reached. It will be sent on the next sync."
        }
        note = ""; date = Date()
    }
}

// MARK: - Sync

struct SyncTab: View {
    @EnvironmentObject var sync: MobileSync
    @State private var picking = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if sync.linked {
                        Label("Linked to iCloud Drive/\(sync.folderName ?? SyncFiles.folderName)", systemImage: "checkmark.icloud.fill")
                            .foregroundStyle(.green)
                        Button { sync.refresh() } label: {
                            HStack { Text("Sync now"); if sync.syncing { Spacer(); ProgressView() } }
                        }
                        row("Last sync", sync.lastSync.map { $0.formatted(date: .omitted, time: .shortened) } ?? "–")
                        row("Waiting for the Mac", "\(sync.pending.count)")
                        Button("Link a different folder") { picking = true }
                        Button("Unlink", role: .destructive) { sync.unlink() }
                    } else {
                        Button { picking = true } label: { Label("Link iCloud folder", systemImage: "icloud.and.arrow.down") }
                    }
                    if let s = sync.status { Text(s).font(.caption).foregroundStyle(.orange) }
                }
                if !sync.pending.isEmpty {
                    Section("Not on the Mac yet") {
                        ForEach(sync.pending) { e in Text(e.summary).font(.subheadline) }
                    }
                }
                Section("How it works") {
                    Text("1. On the Mac: levelUpYourLife → Settings → iPhone → tick “Sync with the iPhone app through iCloud Drive”.")
                    Text("2. Here: Link iCloud folder → iCloud Drive → \(SyncFiles.folderName) → Open.")
                    Text("3. Your Mac's statistics appear here. Anything you log on the phone is imported by the Mac (while it's open).")
                }
                .font(.callout)
            }
            .navigationTitle("Sync")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { sync.link(url) }
            }
        }
    }
}

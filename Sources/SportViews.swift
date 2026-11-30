import SwiftUI
import Charts

// MARK: - Input fields shared by "add" and "edit"

struct ActivityFields: View {
    @Binding var activity: Activity
    var knownSports: [String] = []

    private var reps: Binding<Int> {
        Binding(get: { activity.reps ?? 0 }, set: { activity.reps = max($0, 0) })
    }
    private var seconds: Binding<Int> {
        Binding(get: { activity.seconds ?? 0 }, set: { activity.seconds = max($0, 0) })
    }
    private var km: Binding<Double> {
        Binding(get: { activity.km ?? 0 }, set: { activity.km = max($0, 0) })
    }
    private var sport: Binding<String> {
        Binding(get: { activity.sport ?? "" }, set: { activity.sport = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("When", selection: $activity.date, displayedComponents: [.date, .hourAndMinute])
                .fixedSize()

            switch activity.kind {
            case .pushups, .pullups:
                HStack(spacing: 8) {
                    Text("Reps")
                    TextField("", value: reps, format: .number)
                        .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 64)
                    Stepper("", value: reps, in: 0...10_000).labelsHidden()
                    ForEach([5, 10, 25], id: \.self) { n in
                        Button("+\(n)") { reps.wrappedValue += n }.controlSize(.small)
                    }
                }
            case .plank:
                HStack { Text("Time"); DurationPicker(seconds: seconds) }
            case .run:
                HStack(spacing: 8) {
                    Text("Distance")
                    TextField("", value: km, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 70)
                    Text("km").foregroundStyle(.secondary)
                    Text("Time").padding(.leading, 12)
                    DurationPicker(seconds: seconds)
                }
                if let pace = activity.pace {
                    Text("Pace: \(pace)").font(.caption).foregroundStyle(.secondary)
                }
            case .sport:
                HStack(spacing: 8) {
                    TextField("Sport (e.g. Football, Tennis, Gym)", text: sport)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 220)
                    if !knownSports.isEmpty {
                        Menu {
                            ForEach(knownSports, id: \.self) { s in Button(s) { sport.wrappedValue = s } }
                        } label: { Image(systemName: "list.bullet") }
                        .menuStyle(.borderlessButton).frame(width: 30)
                    }
                    Text("Duration").padding(.leading, 8)
                    DurationPicker(seconds: seconds, showSeconds: false)
                }
            }

            TextField("Note (optional)", text: $activity.note).textFieldStyle(.roundedBorder)
        }
    }
}

/// The sport name shown inside a box, e.g. [ Football ].
struct SportBox: View {
    let name: String
    var body: some View {
        Text(name)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.blue.opacity(0.6), lineWidth: 1))
    }
}

struct ActivityRow: View {
    let activity: Activity
    var showKind = false
    var showDate = false
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if showKind {
                Image(systemName: activity.kind.icon).foregroundStyle(activity.kind.color).frame(width: 22)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if activity.kind == .sport {
                        SportBox(name: activity.sport ?? "Sport")
                    } else if showKind {
                        Text(activity.kind.title).font(.headline)
                    }
                    Text(activity.summary).font(activity.kind == .sport || showKind ? .body : .headline).monospacedDigit()
                }
                Text(activity.date.formatted(date: showDate ? .abbreviated : .omitted, time: .shortened)
                     + (activity.note.isEmpty ? "" : " · \(activity.note)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onEdit) { Image(systemName: "pencil") }
                .buttonStyle(.borderless).help("Edit")
            Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                .buttonStyle(.borderless).help("Delete")
        }
        .padding(.vertical, 2)
    }
}

struct EditActivitySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var activity: Activity
    var knownSports: [String]
    var onSave: (Activity) -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Edit \(activity.kind.title.lowercased())", systemImage: activity.kind.icon)
                .font(.title2.bold())
            ActivityFields(activity: $activity, knownSports: knownSports)
            HStack {
                Button("Delete", role: .destructive) { onDelete(); dismiss() }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    if activity.kind == .sport { activity.sport = activity.sport?.trimmingCharacters(in: .whitespaces) }
                    onSave(activity); dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return)
                .disabled(!activity.isValid)
            }
        }
        .padding(20).frame(width: 560)
    }
}

/// Shared helpers for editing/deleting activities from any sport page.
extension Store {
    func update(_ a: Activity) {
        if let i = activities.firstIndex(where: { $0.id == a.id }) { activities[i] = a }
    }
    func delete(_ a: Activity) {
        activities.removeAll { $0.id == a.id }
    }
}

private func statCard(_ title: String, _ value: String, color: Color = .primary) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.caption).foregroundStyle(.secondary)
        Text(value).font(.title3.bold()).lineLimit(1).foregroundStyle(color)
    }
    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
}

// MARK: - One page per activity type

struct ActivityLogView: View {
    let kind: ActivityKind
    @EnvironmentObject var store: Store
    @State private var draft: Activity
    @State private var editing: Activity?
    private let cal = Calendar.current

    init(kind: ActivityKind) {
        self.kind = kind
        _draft = State(initialValue: .blank(kind))
    }

    private var entries: [Activity] { store.activities.filter { $0.kind == kind } }

    private var days: [(day: Date, items: [Activity])] {
        let dict = Dictionary(grouping: entries) { cal.startOfDay(for: $0.date) }
        return dict.keys.sorted(by: >).map { ($0, dict[$0]!.sorted { $0.date > $1.date }) }
    }

    private func total(_ list: [Activity]) -> Double { list.map(\.metric).reduce(0, +) }

    var body: some View {
        let today = entries.filter { cal.isDateInToday($0.date) }
        let week = cal.dateInterval(of: .weekOfYear, for: Date())!
        let thisWeek = entries.filter { week.includes($0.date) }
        let best = days.map { (day: $0.day, total: total($0.items)) }.max { $0.total < $1.total }

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    statCard("Today", kind.formatTotal(total(today)), color: kind.color)
                    statCard("This week", kind.formatTotal(total(thisWeek)))
                    statCard("Best day", best.map { kind.formatTotal($0.total) } ?? "–")
                    statCard("All time", kind.formatTotal(total(entries)))
                }
                GroupBox {
                    HStack(alignment: .bottom) {
                        ActivityFields(activity: $draft, knownSports: store.knownSports)
                        Button("Add") { add() }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return)
                            .disabled(!draft.isValid)
                    }
                    .padding(6)
                } label: {
                    Label("Log \(kind.title.lowercased())", systemImage: kind.icon)
                }
            }
            .padding()
            Divider()
            if entries.isEmpty {
                Spacer()
                Text("Nothing logged yet.").foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(days, id: \.day) { group in
                        Section {
                            ForEach(group.items) { a in
                                ActivityRow(activity: a, onEdit: { editing = a }, onDelete: { store.delete(a) })
                            }
                        } header: {
                            HStack {
                                Text(group.day.formatted(date: .complete, time: .omitted))
                                Spacer()
                                Text(kind.formatTotal(total(group.items)))
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(kind.title)
        .sheet(item: $editing) { a in
            EditActivitySheet(activity: a, knownSports: store.knownSports,
                              onSave: { store.update($0) }, onDelete: { store.delete(a) })
        }
    }

    private func add() {
        var a = draft
        if kind == .sport { a.sport = a.sport?.trimmingCharacters(in: .whitespaces) }
        a.id = UUID()
        store.logActivities([a])
        // Keep the amounts for quick repeat logging; reset time to now and clear the note.
        draft.id = UUID(); draft.date = Date(); draft.note = ""
    }
}

// MARK: - Sport overview

struct SportOverviewView: View {
    @EnvironmentObject var store: Store
    @AppStorage("sport.rangeDays") private var rangeDays = 30
    @State private var editing: Activity?
    private let cal = Calendar.current

    private var start: Date { cal.date(byAdding: .day, value: -(rangeDays - 1), to: cal.startOfDay(for: Date()))! }
    private var inRange: [Activity] { store.activities.filter { $0.date >= start } }

    private var activeDays: Set<Date> { Set(store.activities.map { cal.startOfDay(for: $0.date) }) }

    private var streak: Int {
        var d = cal.startOfDay(for: Date())
        if !activeDays.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while activeDays.contains(d) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    private func perDay(_ kind: ActivityKind) -> [(day: Date, value: Double)] {
        let list = inRange.filter { $0.kind == kind }
        var sums: [Date: Double] = [:]
        for a in list { sums[cal.startOfDay(for: a.date), default: 0] += a.metric }
        return (0..<rangeDays).map { off in
            let d = cal.date(byAdding: .day, value: off, to: start)!
            return (d, sums[d] ?? 0)
        }
    }

    var body: some View {
        let rangeActive = Set(inRange.map { cal.startOfDay(for: $0.date) })
        let recent = store.activities.sorted { $0.date > $1.date }.prefix(15)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Range", selection: $rangeDays) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                .pickerStyle(.segmented).fixedSize()

                RecordsGrid()

                HStack(spacing: 12) {
                    statCard("Active days", "\(rangeActive.count) / \(rangeDays)")
                    statCard("Activities logged", "\(inRange.count)")
                    statCard("Current streak", "\(streak) day\(streak == 1 ? "" : "s")")
                }
                HStack(spacing: 12) {
                    ForEach(ActivityKind.allCases) { k in
                        statCard(k.title, k.formatTotal(inRange.filter { $0.kind == k }.map(\.metric).reduce(0, +)), color: k.color)
                    }
                }

                if inRange.isEmpty {
                    Text("No activity in the last \(rangeDays) days. Log something in Push-ups, Pull-ups, Plank, Running or Sports.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ActivityKind.allCases) { k in
                        let pts = perDay(k)
                        if pts.contains(where: { $0.value > 0 }) {
                            Label("\(k.title) per day (\(k.chartUnit))", systemImage: k.icon).font(.headline)
                            Chart(pts, id: \.day) { p in
                                BarMark(x: .value("Day", p.day, unit: .day), y: .value(k.chartUnit, k.chartValue(p.value)))
                                    .foregroundStyle(k.color)
                            }
                            .frame(height: 140)
                        }
                    }
                }

                if !recent.isEmpty {
                    Text("Recent activity").font(.headline)
                    VStack(spacing: 0) {
                        ForEach(Array(recent)) { a in
                            ActivityRow(activity: a, showKind: true, showDate: true,
                                        onEdit: { editing = a }, onDelete: { store.delete(a) })
                                .padding(.horizontal, 12).padding(.vertical, 6)
                            Divider()
                        }
                    }
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding()
        }
        .navigationTitle("Sport Overview")
        .sheet(item: $editing) { a in
            EditActivitySheet(activity: a, knownSports: store.knownSports,
                              onSave: { store.update($0) }, onDelete: { store.delete(a) })
        }
    }
}

import SwiftUI

struct TasksView: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var subject = ""
    @State private var deadline = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
    @State private var showDone = true
    @State private var recurrence: Recurrence?

    @AppStorage("sort.tasks") private var sort: ListSort = .date
    @State private var reminderMessage: String?

    private func sorted(_ list: [TaskItem], newestFirst: Bool) -> [TaskItem] {
        switch sort {
        case .date: return list.sorted { newestFirst ? $0.deadline > $1.deadline : $0.deadline < $1.deadline }
        case .name: return list.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .none: return list
        }
    }
    private var pending: [TaskItem] { sorted(store.tasks.filter { !$0.done }, newestFirst: false) }
    private var done: [TaskItem] { sorted(store.tasks.filter { $0.done }, newestFirst: true) }

    var body: some View {
        VStack(spacing: 0) {
            form.padding()
            Divider()
            if store.tasks.isEmpty {
                Spacer()
                Text("No tasks yet. Add one above.").foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    SwiftUI.Section("To do (\(pending.count))") {
                        ForEach(pending) { row($0) }
                    }
                    if !done.isEmpty {
                        SwiftUI.Section("Completed (\(done.count))") {
                            ForEach(done) { row($0) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Tasks")
        .alert(reminderMessage ?? "", isPresented: Binding(get: { reminderMessage != nil }, set: { if !$0 { reminderMessage = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .toolbar { ToolbarItem { SortMenu(sort: $sort, dateLabel: "Deadline", nameLabel: "Title") } }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Task (e.g. Finish essay)", text: $title).textFieldStyle(.roundedBorder)
                TextField("Subject (optional)", text: $subject).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                DatePicker("Deadline", selection: $deadline, displayedComponents: [.date, .hourAndMinute]).fixedSize()
                Button("Add task") {
                    var rec = recurrence
                    rec?.seriesStart = deadline
                    store.tasks.append(TaskItem(title: title.trimmingCharacters(in: .whitespaces),
                                                subject: subject.trimmingCharacters(in: .whitespaces),
                                                deadline: deadline, recurrence: rec))
                    title = ""; subject = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return)
            }
            RepeatPicker(recurrence: $recurrence, anchor: deadline)
        }
    }

    private func status(_ t: TaskItem) -> (String, Color) {
        let full = t.deadline.formatted(date: .abbreviated, time: .shortened)
        if t.done { return (full, .secondary) }
        let cal = Calendar.current
        let diff = t.deadline.timeIntervalSinceNow
        if diff < 0 {
            let late = Int(-diff)
            let text: String
            if late < 3600 { text = "\(max(late / 60, 1)) min" }
            else if late < 86400 { text = "\(late / 3600) h" }
            else { text = "\(late / 86400) day\(late / 86400 == 1 ? "" : "s")" }
            return ("Overdue by \(text)", .red)
        }
        let time = t.deadline.formatted(date: .omitted, time: .shortened)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: t.deadline)).day ?? 0
        switch days {
        case 0: return ("Due today at \(time)", .orange)
        case 1: return ("Due tomorrow at \(time)", .orange)
        default: return ("Due in \(days) days · \(full)", .secondary)
        }
    }

    /// Change or stop a task's repeat.
    private func repeatMenu(_ t: TaskItem) -> some View {
        Menu {
            Button("Never") { setRepeat(t, nil) }
            Divider()
            ForEach(RepeatFrequency.allCases) { f in
                Button { setRepeat(t, f) } label: {
                    if t.recurrence?.frequency == f { Label(f.title, systemImage: "checkmark") } else { Text(f.title) }
                }
            }
        } label: { Image(systemName: "arrow.triangle.2.circlepath") }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Repeat")
    }

    private func setRepeat(_ t: TaskItem, _ f: RepeatFrequency?) {
        guard let i = store.tasks.firstIndex(where: { $0.id == t.id }) else { return }
        store.tasks[i].recurrence = f.map {
            Recurrence(frequency: $0, until: t.recurrence?.until, seriesStart: t.recurrence?.seriesStart ?? t.deadline)
        }
    }

    private func row(_ t: TaskItem) -> some View {
        let st = status(t)
        return HStack {
            Toggle("", isOn: Binding(
                get: { t.done },
                set: { v in store.setTask(t.id, done: v) { reminderMessage = $0 } }
            )).toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading) {
                Text(t.title).strikethrough(t.done).foregroundStyle(t.done ? .secondary : .primary)
                if !t.subject.isEmpty { Text(t.subject).font(.caption).foregroundStyle(.secondary) }
                if let rec = t.recurrence { RepeatBadge(recurrence: rec) }
            }
            Spacer()
            if !t.done { repeatMenu(t) }
            Text(st.0).font(.caption).foregroundStyle(st.1)
            Button { store.syncTaskToReminders(t.id, create: true) { reminderMessage = $0 } } label: {
                Image(systemName: t.reminderID != nil ? "bell.fill" : "bell")
                    .foregroundStyle(t.reminderID != nil ? Color.green : Color.primary)
            }
            .buttonStyle(.borderless)
            .disabled(t.reminderID != nil)
            .help(t.reminderID != nil ? "In Reminders" : "Add to Reminders")
            Button(role: .destructive) {
                store.removeReminder(t.reminderID)
                store.tasks.removeAll { $0.id == t.id }
            } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
        }
    }
}

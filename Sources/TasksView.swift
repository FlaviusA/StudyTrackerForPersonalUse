import SwiftUI

struct TasksView: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var subject = ""
    @State private var deadline = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
    @State private var showDone = true
    @State private var recurrence: Recurrence?
    @State private var estimate = 0
    @AppStorage(Store.kTaskTimeCountsAsStudy) private var countAsStudy = true

    @AppStorage("sort.tasks") private var sort: ListSort = .date
    @State private var reminderMessage: String?
    @State private var editing: TaskItem?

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
            if let running = store.runningTask { workingBar(running) }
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
        .sheet(item: $editing) { t in
            TaskSheet(task: t, subjects: store.knownSubjects,
                      linkedEvent: !t.done && store.events.contains { $0.taskID == t.id }) { title, subject, deadline in
                store.updateTask(t.id, title: title, subject: subject, deadline: deadline) { reminderMessage = $0 }
            }
        }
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
                                                deadline: deadline, recurrence: rec,
                                                estimate: estimate > 0 ? estimate : nil))
                    title = ""; subject = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return)
            }
            // Labels keep their size (fixedSize) so a narrow window can't squeeze them into vertical text.
            HStack(spacing: 14) {
                Text("Estimate").fixedSize()
                DurationPicker(seconds: $estimate, showSeconds: false)
                    .fixedSize()
                    .help("How long you expect it to take (time box). Leave at 0 for no estimate.")
                Divider().frame(height: 18)
                RepeatPicker(recurrence: $recurrence, anchor: deadline)
                Spacer(minLength: 0)
            }
            Toggle("Count to studies", isOn: $countAsStudy)
                .toggleStyle(.checkbox)
                .fixedSize()
                .help("When you stop a task's timer, the time is added to your Study Log under the task's subject.")
        }
    }

    // MARK: time boxing

    private func workingBar(_ t: TaskItem) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let spent = t.spentNow(at: ctx.date)
            HStack(spacing: 10) {
                Image(systemName: "record.circle").foregroundStyle(.red)
                Text("Working on **\(t.title)**")
                Text(formatDuration(spent)).monospacedDigit()
                if let est = t.estimate {
                    Text("of \(formatHM(est))").foregroundStyle(.secondary)
                    if spent > est { Text("over by \(formatHM(spent - est))").foregroundStyle(.red).bold() }
                }
                Spacer()
                Button { store.stopTask(t.id) } label: { Label("Stop", systemImage: "pause.fill") }
                Button { store.setTask(t.id, done: true) { reminderMessage = $0 } } label: { Label("Done", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(Color.green.opacity(0.1))
        }
    }

    private func timeColor(_ spent: Int, _ est: Int) -> Color {
        spent > est ? .red : Double(spent) >= Double(est) * 0.8 ? .orange : .accentColor
    }

    @ViewBuilder private func timeLine(_ t: TaskItem) -> some View {
        if t.startedAt != nil {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in timeInfo(t, now: ctx.date) }
        } else if t.estimate != nil || (t.spent ?? 0) > 0 {
            timeInfo(t, now: Date())
        }
    }

    private func timeInfo(_ t: TaskItem, now: Date) -> some View {
        let spent = t.spentNow(at: now)
        let running = t.startedAt != nil
        return HStack(spacing: 6) {
            if running { Image(systemName: "record.circle").foregroundStyle(.red) }
            if let est = t.estimate {
                ProgressView(value: min(Double(spent) / Double(max(est, 1)), 1))
                    .tint(timeColor(spent, est)).frame(width: 80)
                if t.done {
                    Text("Took \(formatHM(spent)) · est. \(formatHM(est))")
                        .foregroundStyle(spent > est ? .red : .green)
                } else {
                    Text("\(running ? formatDuration(spent) : formatHM(spent)) / \(formatHM(est))").monospacedDigit()
                    if spent > est { Text("over by \(formatHM(spent - est))").foregroundStyle(.red).bold() }
                }
            } else {
                Text(t.done ? "Took \(formatHM(spent))" : "Spent \(running ? formatDuration(spent) : formatHM(spent))").monospacedDigit()
            }
        }
        .font(.caption)
    }

    private func estimateMenu(_ t: TaskItem) -> some View {
        Menu {
            ForEach([15, 30, 45, 60, 90, 120, 180, 240], id: \.self) { m in
                Button { store.setEstimate(t.id, m * 60) } label: {
                    if t.estimate == m * 60 { Label(formatHM(m * 60), systemImage: "checkmark") } else { Text(formatHM(m * 60)) }
                }
            }
            Divider()
            Button("No estimate") { store.setEstimate(t.id, nil) }
        } label: { Image(systemName: "stopwatch") }
        .menuStyle(.borderlessButton).fixedSize()
        .help(t.estimate.map { "Estimate: \(formatHM($0))" } ?? "Set a time estimate")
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
                timeLine(t)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { editing = t }
            Spacer()
            if !t.done {
                Button { t.startedAt == nil ? store.startTask(t.id) : store.stopTask(t.id) } label: {
                    Image(systemName: t.startedAt == nil ? "play.circle.fill" : "pause.circle.fill")
                        .font(.title3)
                        .foregroundStyle(t.startedAt == nil ? Color.green : Color.orange)
                }
                .buttonStyle(.borderless)
                .help(t.startedAt == nil ? "Start working on this task" : "Stop working on this task")
                estimateMenu(t)
                repeatMenu(t)
            }
            Text(st.0).font(.caption).foregroundStyle(st.1)
            Button { editing = t } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .help("Edit task, subject and deadline")
            Button { store.syncTaskToReminders(t.id, create: true) { reminderMessage = $0 } } label: {
                Image(systemName: t.reminderID != nil ? "bell.fill" : "bell")
                    .foregroundStyle(t.reminderID != nil ? Color.green : Color.primary)
            }
            .buttonStyle(.borderless)
            .disabled(t.reminderID != nil)
            .help(t.reminderID != nil ? "In Reminders" : "Add to Reminders")
            Button(role: .destructive) {
                if t.startedAt != nil { store.stopTask(t.id) }
                store.removeReminder(t.reminderID)
                store.deleteTask(t.id)
            } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
        }
        .contextMenu { Button("Edit…") { editing = t } }
    }
}

/// Edits a task's text, subject and deadline.
struct TaskSheet: View {
    @Environment(\.dismiss) private var dismiss
    let task: TaskItem
    var subjects: [String]
    var linkedEvent: Bool
    var onSave: (_ title: String, _ subject: String, _ deadline: Date) -> Void

    @State private var title: String
    @State private var subject: String
    @State private var deadline: Date

    init(task: TaskItem, subjects: [String], linkedEvent: Bool, onSave: @escaping (String, String, Date) -> Void) {
        self.task = task
        self.subjects = subjects
        self.linkedEvent = linkedEvent
        self.onSave = onSave
        _title = State(initialValue: task.title)
        _subject = State(initialValue: task.subject)
        _deadline = State(initialValue: task.deadline)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit task").font(.title2.bold())
            TextField("Task (e.g. Finish essay)", text: $title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Subject (optional)", text: $subject).textFieldStyle(.roundedBorder)
                if !subjects.isEmpty {
                    Menu {
                        ForEach(subjects, id: \.self) { s in Button(s) { subject = s } }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).frame(width: 30)
                    .help("Pick a subject you already use")
                }
            }
            DatePicker("Deadline", selection: $deadline, displayedComponents: [.date, .hourAndMinute]).fixedSize()
            if task.recurrence != nil && deadline != task.deadline {
                Text("The repeat continues from the new deadline.").font(.caption).foregroundStyle(.secondary)
            }
            if linkedEvent {
                Label("The linked calendar event is updated too", systemImage: "link").font(.caption).foregroundStyle(.secondary)
            }
            if task.reminderID != nil {
                Label("In Reminders – changes update the reminder", systemImage: "bell.fill").font(.caption).foregroundStyle(.green)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(trimmedTitle, subject.trimmingCharacters(in: .whitespacesAndNewlines), deadline)
                    dismiss()
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.return).disabled(trimmedTitle.isEmpty)
            }
        }
        .padding(20).frame(width: 460)
    }
}

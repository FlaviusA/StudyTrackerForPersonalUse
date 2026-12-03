import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var store: Store
    @State private var month = Date().startOfMonth
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var editing: EventDraft?
    @State private var message: String?
    @State private var deleting: (event: CalendarEvent, day: Date)?
    @State private var importing = false
    private let cal = Calendar.current

    /// Wraps an event for the sheet, remembering whether it's new and which day was clicked.
    struct EventDraft: Identifiable {
        var event: CalendarEvent
        var isNew: Bool
        var day: Date? = nil
        var id: UUID { event.id }
    }

    /// Events happening on a day, including occurrences of repeating events (moved to that day).
    private func events(on day: Date) -> [CalendarEvent] {
        store.events.compactMap { $0.occurrence(on: day) }.sorted { $0.start < $1.start }
    }
    private func tasks(on day: Date) -> [TaskItem] {
        store.tasks.filter { cal.isDate($0.deadline, inSameDayAs: day) }.sorted { $0.deadline < $1.deadline }
    }
    /// Future repeats of open repeating tasks (they become real tasks when the previous one is ticked off).
    private func upcomingRepeats(on day: Date) -> [TaskItem] {
        store.tasks.compactMap { $0.projected(on: day) }.sorted { $0.deadline < $1.deadline }
    }
    private func exams(on day: Date) -> [Exam] {
        store.exams.filter { cal.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }
    private func expenses(on day: Date) -> [Expense] {
        store.expenses.filter { cal.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }
    private func original(_ e: CalendarEvent) -> CalendarEvent { store.events.first { $0.id == e.id } ?? e }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                grid
                Divider()
                dayPanel
            }
            .padding()
        }
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItemGroup {
                Button("Today") { month = Date().startOfMonth; selected = cal.startOfDay(for: Date()) }
                Button { importing = true } label: { Label("Import", systemImage: "square.and.arrow.down") }
                    .help("Import events from Apple Calendar or Google Calendar")
                Button { newEvent(on: selected) } label: { Label("New event", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { draft in
            EventSheet(event: draft.event, isNew: draft.isNew, occurrenceDay: draft.day,
                       onSave: { e, alsoTask, toReminders in save(e, isNew: draft.isNew, alsoTask: alsoTask, toReminders: toReminders) },
                       onDelete: { all in delete(draft.event, onlyDay: all ? nil : draft.day) })
        }
        .sheet(isPresented: $importing) { CalendarImportSheet() }
        .confirmationDialog("Delete “\(deleting?.event.title ?? "")”?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let d = deleting {
                Button("Delete only this one (\(d.day.formatted(date: .abbreviated, time: .omitted)))", role: .destructive) {
                    delete(d.event, onlyDay: d.day)
                }
                Button("Delete all occurrences", role: .destructive) { delete(d.event, onlyDay: nil) }
            }
        } message: { Text("This event repeats.") }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: month grid

    private var header: some View {
        HStack {
            Button { month = cal.date(byAdding: .month, value: -1, to: month)! } label: { Image(systemName: "chevron.left") }
            Text(month.formatted(.dateTime.month(.wide).year())).font(.title2.bold()).frame(minWidth: 200)
            Button { month = cal.date(byAdding: .month, value: 1, to: month)! } label: { Image(systemName: "chevron.right") }
            Spacer()
            HStack(spacing: 12) {
                Label("Exam", systemImage: "circle.fill").foregroundStyle(.red)
                Label("Event", systemImage: "circle.fill").foregroundStyle(.blue)
                Label("Task", systemImage: "circle.fill").foregroundStyle(.orange)
            }
            .font(.caption).labelStyle(.titleAndIcon)
        }
    }

    private var grid: some View {
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let symbols = (0..<7).map { cal.shortWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(symbols, id: \.self) {
                    Text($0).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 76) }
                ForEach(0..<days, id: \.self) { i in
                    dayCell(cal.date(byAdding: .day, value: i, to: month)!)
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        // Built step by step: one long expression is too slow for the compiler to type-check.
        var items: [(String, Color, Bool)] = []
        items += exams(on: day).map { e -> (String, Color, Bool) in ("🎓 " + e.displayTitle, .red, false) }
        let spent = expenses(on: day).map(\.amount).reduce(0, +)
        if spent > 0 { items.append(("💸 " + formatLei(spent), .green, false)) }
        items += events(on: day).map { e -> (String, Color, Bool) in (e.title, .blue, false) }
        items += tasks(on: day).map { t -> (String, Color, Bool) in (t.title, .orange, t.done) }
        items += upcomingRepeats(on: day).map { t -> (String, Color, Bool) in ("↻ " + t.title, Color.orange.opacity(0.45), false) }
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let isToday = cal.isDateInToday(day)
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(cal.component(.day, from: day))")
                .font(.caption.bold())
                .foregroundStyle(isToday ? Color.white : Color.primary)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(isToday ? Color.red : Color.clear, in: Capsule())
            ForEach(Array(items.prefix(3).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 3) {
                    Circle().fill(item.1).frame(width: 5, height: 5)
                    Text(item.0).font(.system(size: 10)).lineLimit(1).strikethrough(item.2)
                }
            }
            if items.count > 3 {
                Text("+\(items.count - 3) more").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: 76, alignment: .topLeading)
        .background(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { selected = day; newEvent(on: day) }
        .onTapGesture { selected = day }
        .help("Click to select, double-click to add an event")
    }

    // MARK: selected day

    private var dayPanel: some View {
        let evs = events(on: selected)
        let tks = tasks(on: selected)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(selected.formatted(date: .complete, time: .omitted)).font(.headline)
                Spacer()
                Button { newEvent(on: selected) } label: { Label("Add event", systemImage: "plus") }
            }
            let exs = exams(on: selected)
            let exps = expenses(on: selected)
            if exs.isEmpty && evs.isEmpty && tks.isEmpty && exps.isEmpty && upcomingRepeats(on: selected).isEmpty {
                Text("Nothing on this day. Double-click a day or use Add event.").foregroundStyle(.secondary)
            }
            if !exs.isEmpty {
                Text("Exams").font(.subheadline.bold()).foregroundStyle(.red)
                ForEach(exs) { e in
                    let p = store.plan(e)
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.red).frame(width: 4, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.displayTitle).font(.headline)
                            Text(e.date.formatted(date: .omitted, time: .shortened)
                                 + " · studied \(formatHM(Int(p.studiedHours * 3600))) of \(formatGoalNumber(e.targetHours)) h")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(countdownText(p.daysLeft)).font(.caption.bold()).foregroundStyle(.red)
                    }
                    .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if !exps.isEmpty {
                HStack {
                    Text("Spending").font(.subheadline.bold()).foregroundStyle(.green)
                    Spacer()
                    Text("Total " + formatLei(exps.map(\.amount).reduce(0, +)))
                        .font(.subheadline.bold()).monospacedDigit().foregroundStyle(.green)
                }
                ForEach(exps) { x in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(x.category.color).frame(width: 4, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.category.label)
                            if !x.note.isEmpty { Text(x.note).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text(formatLei(x.amount)).monospacedDigit()
                    }
                    .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if !evs.isEmpty {
                Text("Events").font(.subheadline.bold()).foregroundStyle(.blue)
                ForEach(evs) { eventRow($0) }
            }
            if !tks.isEmpty {
                Text("Tasks due").font(.subheadline.bold()).foregroundStyle(.orange)
                ForEach(tks) { taskRow($0) }
            }
            let ups = upcomingRepeats(on: selected)
            if !ups.isEmpty {
                Text("Upcoming repeats").font(.subheadline.bold()).foregroundStyle(.orange.opacity(0.7))
                ForEach(ups) { t in
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.orange.opacity(0.7))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).foregroundStyle(.secondary)
                            Text("Due " + t.deadline.formatted(date: .omitted, time: .shortened)
                                 + " · becomes a task when the previous one is ticked off")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(8).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func timeText(_ e: CalendarEvent) -> String {
        if e.allDay { return "All day" }
        let s = e.start.formatted(date: .omitted, time: .shortened)
        if let end = e.end { return "\(s) – \(end.formatted(date: .omitted, time: .shortened))" }
        return s
    }

    private func reminderButton(exported: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(exported ? "In Reminders" : "Add to Reminders", systemImage: exported ? "bell.fill" : "bell")
                .foregroundStyle(exported ? Color.green : Color.primary)
        }
        .buttonStyle(.borderless)
        .disabled(exported)
    }

    private func eventRow(_ e: CalendarEvent) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(Color.blue).frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(e.title).font(.headline)
                    if e.taskID != nil { Image(systemName: "link").font(.caption).foregroundStyle(.secondary).help("Linked to a task") }
                }
                Text(timeText(e) + (e.notes.isEmpty ? "" : " · \(e.notes)")).font(.caption).foregroundStyle(.secondary)
                if let rec = e.recurrence { RepeatBadge(recurrence: rec) }
                if let src = e.source {
                    Label(src, systemImage: "square.and.arrow.down").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            reminderButton(exported: e.reminderID != nil) {
                store.syncEventToReminders(e.id, create: true) { message = $0 }
            }
            Button { editing = EventDraft(event: original(e), isNew: false, day: selected) } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless).help(e.recurrence != nil ? "Edit (all occurrences)" : "Edit")
            Button(role: .destructive) {
                if e.recurrence != nil { deleting = (original(e), selected) } else { delete(e, onlyDay: nil) }
            } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).help("Delete")
        }
        .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func taskRow(_ t: TaskItem) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { t.done },
                set: { v in store.setTask(t.id, done: v) { message = $0 } }
            )).toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(t.title).strikethrough(t.done).foregroundStyle(t.done ? .secondary : .primary)
                Text("Due " + t.deadline.formatted(date: .omitted, time: .shortened) + (t.subject.isEmpty ? "" : " · \(t.subject)"))
                    .font(.caption).foregroundStyle(.secondary)
                if let rec = t.recurrence { RepeatBadge(recurrence: rec) }
            }
            Spacer()
            reminderButton(exported: t.reminderID != nil) {
                store.syncTaskToReminders(t.id, create: true) { message = $0 }
            }
        }
        .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: actions

    private func newEvent(on day: Date) {
        // Default to 9:00 on that day (or the next full hour if it's today and later than 9).
        var start = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
        if cal.isDateInToday(day), start < Date() {
            start = cal.date(byAdding: .hour, value: 1, to: cal.dateInterval(of: .hour, for: Date())!.start)!
        }
        editing = EventDraft(event: CalendarEvent(title: "", start: start), isNew: true)
    }

    private func save(_ e: CalendarEvent, isNew: Bool, alsoTask: Bool, toReminders: Bool) {
        var e = e
        if isNew && alsoTask {
            var rec = e.recurrence
            rec?.seriesStart = e.start
            let t = TaskItem(title: e.title, deadline: e.start, recurrence: rec)
            store.tasks.append(t)
            e.taskID = t.id
        }
        // Keep a linked task in step with its event.
        if !isNew, let tid = e.taskID, let i = store.tasks.firstIndex(where: { $0.id == tid }), !store.tasks[i].done {
            store.tasks[i].title = e.title
            store.tasks[i].deadline = e.start
            var rec = e.recurrence
            rec?.seriesStart = e.start
            store.tasks[i].recurrence = rec
            store.syncTaskToReminders(tid) { message = $0 }
        }
        if let i = store.events.firstIndex(where: { $0.id == e.id }) { store.events[i] = e } else { store.events.append(e) }
        selected = cal.startOfDay(for: e.start)
        month = e.start.startOfMonth
        store.syncEventToReminders(e.id, create: toReminders) { message = $0 }
    }

    /// `onlyDay`: remove just that occurrence of a repeating event; nil removes the event (all occurrences).
    private func delete(_ e: CalendarEvent, onlyDay: Date?) {
        if let day = onlyDay, e.recurrence != nil, let i = store.events.firstIndex(where: { $0.id == e.id }) {
            store.events[i].skipped = (store.events[i].skipped ?? []) + [dayKey(day)]
            return
        }
        store.removeReminder(e.reminderID)
        // Remember deleted imports so importing again doesn't bring them back.
        if let key = e.importKey, !store.ignoredImports.contains(key) { store.ignoredImports.append(key) }
        store.events.removeAll { $0.id == e.id }
    }
}

struct EventSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var event: CalendarEvent
    let isNew: Bool
    var occurrenceDay: Date? = nil
    var onSave: (CalendarEvent, Bool, Bool) -> Void
    var onDelete: (_ allOccurrences: Bool) -> Void

    @AppStorage("calendar.alsoTask") private var alsoTask = false
    @AppStorage("calendar.toReminders") private var toReminders = true
    @State private var hasEnd = false
    private let cal = Calendar.current

    private func moveTo(daysFromToday n: Int) {
        let target = cal.date(byAdding: .day, value: n, to: cal.startOfDay(for: Date()))!
        let t = cal.dateComponents([.hour, .minute], from: event.start)
        let newStart = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: target)!
        if let end = event.end { event.end = newStart.addingTimeInterval(end.timeIntervalSince(event.start)) }
        event.start = newStart
    }

    private var valid: Bool {
        !event.title.trimmingCharacters(in: .whitespaces).isEmpty && (!hasEnd || (event.end ?? event.start) >= event.start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New event" : "Edit event").font(.title2.bold())
            TextField("Title (e.g. Math exam)", text: $event.title).textFieldStyle(.roundedBorder)

            HStack {
                DatePicker("Starts", selection: $event.start,
                           displayedComponents: event.allDay ? [.date] : [.date, .hourAndMinute]).fixedSize()
                Button("Today") { moveTo(daysFromToday: 0) }.controlSize(.small)
                Button("Tomorrow") { moveTo(daysFromToday: 1) }.controlSize(.small)
            }
            Toggle("All day", isOn: $event.allDay)
            if !event.allDay {
                HStack {
                    Toggle("End time", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("", selection: Binding(get: { event.end ?? event.start.addingTimeInterval(3600) },
                                                          set: { event.end = $0 }),
                                   displayedComponents: [.date, .hourAndMinute]).labelsHidden().fixedSize()
                    }
                }
            }
            RepeatPicker(recurrence: $event.recurrence, anchor: event.start)
            if event.recurrence != nil && !isNew {
                Text("Changes apply to all occurrences.").font(.caption).foregroundStyle(.secondary)
            }
            TextField("Notes (optional)", text: $event.notes).textFieldStyle(.roundedBorder)

            Divider()
            if isNew {
                Toggle("Also add as a task (shows up in Tasks)", isOn: $alsoTask)
                Toggle("Add to Reminders (alert at the start time)", isOn: $toReminders)
            } else {
                if event.taskID != nil {
                    Label("Linked task is updated too", systemImage: "link").font(.caption).foregroundStyle(.secondary)
                }
                if event.reminderID != nil {
                    Label("In Reminders – changes update the reminder", systemImage: "bell.fill").font(.caption).foregroundStyle(.green)
                } else {
                    Toggle("Add to Reminders", isOn: $toReminders)
                }
            }

            HStack {
                if !isNew {
                    if event.recurrence != nil, occurrenceDay != nil {
                        Menu("Delete") {
                            Button("Only this one (\(occurrenceDay!.formatted(date: .abbreviated, time: .omitted)))") { onDelete(false); dismiss() }
                            Button("All occurrences") { onDelete(true); dismiss() }
                        }
                        .fixedSize()
                    } else {
                        Button("Delete", role: .destructive) { onDelete(true); dismiss() }
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button(isNew ? "Add" : "Save") {
                    var e = event
                    e.title = e.title.trimmingCharacters(in: .whitespaces)
                    if e.allDay || !hasEnd { e.end = nil }
                    if e.allDay { e.start = cal.startOfDay(for: e.start) }
                    onSave(e, isNew && alsoTask, toReminders)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return)
                .disabled(!valid)
            }
        }
        .padding(20).frame(width: 480)
        .onAppear { hasEnd = event.end != nil }
    }
}

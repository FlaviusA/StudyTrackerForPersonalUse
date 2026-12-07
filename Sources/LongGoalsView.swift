import SwiftUI

/// Reads "3", "2.5" or "2,5" (comma or dot as decimal separator); negatives allowed. Nil for anything else or 0.
func parseGoalAmount(_ text: String) -> Double? {
    let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard let v = Double(t), v != 0, v.isFinite else { return nil }
    return v
}

// MARK: - Header (title, numbers, bar, deadline) – used on the Goals page and the Dashboard

struct LongGoalHeader: View {
    let goal: LongGoal
    let progress: LongGoalProgress
    var compact = false

    private var color: Color {
        if goal.achieved != nil || progress.reached { return .green }
        return progress.onTrack ? .accentColor : .orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: goal.icon).foregroundStyle(color)
                Text(goal.title).font(compact ? .subheadline : .headline).lineLimit(1)
                Spacer()
                Text("\(formatGoalNumber(progress.value)) / \(formatGoalNumber(progress.target)) \(goal.displayUnit)")
                    .monospacedDigit().font(compact ? .caption : .body)
                if goal.achieved != nil || progress.reached { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
            }
            ProgressView(value: progress.fraction).tint(color)
            Text(statusText).font(.caption).foregroundStyle(progress.onTrack || progress.reached ? Color.secondary : Color.orange)
        }
    }

    private var statusText: String {
        var parts: [String] = []
        if let a = goal.achieved {
            parts.append("Achieved \(a.formatted(date: .abbreviated, time: .omitted)) 🎉")
            return parts.joined()
        }
        if !compact { parts.append("Since \(goal.start.formatted(date: .abbreviated, time: .omitted))") }
        if let dl = goal.deadline, let days = progress.daysLeft {
            let due = "due \(dl.formatted(date: .abbreviated, time: .omitted))"
            if days > 0 { parts.append("\(due) (\(days) day\(days == 1 ? "" : "s") left)") }
            else if days == 0 { parts.append("\(due) (today)") }
            else { parts.append("\(due) (\(-days) day\(days == -1 ? "" : "s") ago)") }
        } else if !compact {
            parts.append("no deadline")
        }
        if progress.reached {
            parts.append("Target reached 🎉")
        } else if let days = progress.daysLeft, days > 0, goal.kind != .milestones {
            let perWeek = (progress.target - progress.value) / (Double(days) / 7)
            parts.append("\(progress.onTrack ? "on track" : "behind") · \(formatGoalNumber(perWeek)) \(goal.displayUnit)/week to finish on time")
        } else if progress.expected != nil, goal.kind == .milestones, !progress.onTrack {
            parts.append("behind schedule")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Card on the Goals page (header + logging / checklist + actions)

struct LongGoalCard: View {
    @EnvironmentObject var store: Store
    let goal: LongGoal
    var onEdit: () -> Void

    @State private var amountText = ""
    @State private var entryNote = ""
    @State private var entryDate = Date()
    @State private var showHistory = false
    @State private var confirmDelete = false

    var body: some View {
        let p = store.progress(goal)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                LongGoalHeader(goal: goal, progress: p)
                Button(action: onEdit) { Image(systemName: "pencil") }.buttonStyle(.borderless).help("Edit")
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("Delete")
            }
            if !goal.note.isEmpty {
                Text(goal.note).font(.callout).foregroundStyle(.secondary)
            }
            if goal.achieved == nil {
                switch goal.kind {
                case .number: logForm
                case .milestones: checklist
                case .tracked:
                    Text("Counted automatically from your \(goal.metric?.title.lowercased() ?? "data").")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if goal.kind == .number && !goal.entries.isEmpty { history }
            HStack {
                Spacer()
                if goal.achieved == nil {
                    Button { update { $0.achieved = Date() } } label: { Label("Mark achieved", systemImage: "checkmark.seal") }
                } else {
                    Button { update { $0.achieved = nil } } label: { Label("Reopen", systemImage: "arrow.uturn.backward") }
                }
            }
            .controlSize(.small)
        }
        .padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .confirmationDialog("Delete “\(goal.title)”?", isPresented: $confirmDelete) {
            Button("Delete goal", role: .destructive) { store.longGoals.removeAll { $0.id == goal.id } }
        } message: {
            Text("Its progress history is deleted too.")
        }
    }

    private func update(_ change: (inout LongGoal) -> Void) {
        guard let i = store.longGoals.firstIndex(where: { $0.id == goal.id }) else { return }
        change(&store.longGoals[i])
    }

    private var logForm: some View {
        HStack {
            DatePicker("", selection: $entryDate, displayedComponents: .date).labelsHidden().fixedSize()
            TextField("Amount", text: $amountText).textFieldStyle(.roundedBorder).frame(width: 90).onSubmit(log)
            Text(goal.unit).foregroundStyle(.secondary)
            TextField("Note (optional)", text: $entryNote).textFieldStyle(.roundedBorder).onSubmit(log)
            Button("Log", action: log).disabled(parseGoalAmount(amountText) == nil)
        }
    }

    private func log() {
        guard let amount = parseGoalAmount(amountText) else { return }
        let entry = LongGoalEntry(date: entryDate, amount: amount, note: entryNote.trimmingCharacters(in: .whitespaces))
        update { $0.entries.append(entry) }
        amountText = ""; entryNote = ""; entryDate = Date()
    }

    private var history: some View {
        DisclosureGroup("History (\(goal.entries.count))", isExpanded: $showHistory) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(goal.entries.sorted { $0.date > $1.date }) { e in
                    HStack {
                        Text(e.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                            .frame(width: 110, alignment: .leading)
                        Text("\(e.amount > 0 ? "+" : "")\(formatGoalNumber(e.amount)) \(goal.unit)").monospacedDigit()
                        if !e.note.isEmpty { Text(e.note).foregroundStyle(.secondary).lineLimit(1) }
                        Spacer()
                        Button(role: .destructive) { update { $0.entries.removeAll { $0.id == e.id } } } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                    .font(.callout)
                }
            }
            .padding(.top, 4)
        }
        .font(.callout)
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 4) {
            if goal.milestones.isEmpty {
                Text("No steps yet. Add some with the pencil button.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(goal.milestones) { m in
                HStack {
                    Button {
                        update { g in
                            if let i = g.milestones.firstIndex(where: { $0.id == m.id }) {
                                g.milestones[i].doneDate = m.done ? nil : Date()
                            }
                        }
                    } label: {
                        Image(systemName: m.done ? "checkmark.circle.fill" : "circle").foregroundStyle(m.done ? .green : .secondary)
                    }
                    .buttonStyle(.borderless)
                    Text(m.title).strikethrough(m.done).foregroundStyle(m.done ? .secondary : .primary)
                    Spacer()
                    if let d = m.doneDate {
                        Text(d.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Editor

struct LongGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var goal: LongGoal
    let isNew: Bool
    var onSave: (LongGoal) -> Void

    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var newStep = ""

    init(goal: LongGoal, isNew: Bool, onSave: @escaping (LongGoal) -> Void) {
        _goal = State(initialValue: goal)
        self.isNew = isNew; self.onSave = onSave
        _hasDeadline = State(initialValue: goal.deadline != nil)
        _deadline = State(initialValue: goal.deadline
            ?? Calendar.current.date(byAdding: .month, value: 6, to: Calendar.current.startOfDay(for: Date()))!)
    }

    private var canSave: Bool {
        guard !goal.title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        switch goal.kind {
        case .number: return goal.target > 0
        case .tracked: return goal.target > 0 && goal.metric != nil
        case .milestones: return !goal.milestones.isEmpty || !newStep.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New long-term goal" : "Edit long-term goal").font(.title2.bold())
            TextField("Goal, e.g. Read 24 books in 2027", text: $goal.title).textFieldStyle(.roundedBorder)
            TextField("Why it matters / notes (optional)", text: $goal.note, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...4)

            Picker("Progress", selection: $goal.kind) {
                ForEach(LongGoalKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(goal.kind.hint).font(.caption).foregroundStyle(.secondary)

            switch goal.kind {
            case .number:
                HStack {
                    Text("Target")
                    TextField("", value: $goal.target, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 90)
                    TextField("unit, e.g. books", text: $goal.unit).textFieldStyle(.roundedBorder).frame(width: 140)
                }
            case .tracked:
                Picker("What", selection: $goal.metric) {
                    ForEach(longGoalMetrics) { Label($0.title, systemImage: $0.icon).tag(Optional($0)) }
                }
                HStack {
                    Text("Target")
                    TextField("", value: $goal.target, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 90)
                    Text(goal.metric?.unit ?? "").foregroundStyle(.secondary)
                }
            case .milestones:
                milestoneEditor
            }

            HStack {
                DatePicker("Start", selection: $goal.start, displayedComponents: .date).fixedSize()
                Spacer().frame(width: 20)
                Toggle("Deadline", isOn: $hasDeadline)
                if hasDeadline {
                    DatePicker("", selection: $deadline, in: goal.start..., displayedComponents: .date).labelsHidden().fixedSize()
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(isNew ? "Add" : "Save", action: save)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return).disabled(!canSave)
            }
        }
        .padding(20).frame(width: 520)
        .onChange(of: goal.kind) { _, kind in
            if kind == .tracked && goal.metric == nil { goal.metric = .studyTime }
        }
    }

    private var milestoneEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Steps").font(.subheadline.bold())
            ForEach($goal.milestones) { $m in
                HStack {
                    Image(systemName: m.done ? "checkmark.circle.fill" : "circle").foregroundStyle(m.done ? .green : .secondary)
                    TextField("Step", text: $m.title).textFieldStyle(.roundedBorder)
                    Button { move(m.id, -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.borderless)
                        .disabled(goal.milestones.first?.id == m.id)
                    Button { move(m.id, 1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.borderless)
                        .disabled(goal.milestones.last?.id == m.id)
                    Button(role: .destructive) { goal.milestones.removeAll { $0.id == m.id } } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                TextField("New step, e.g. Pass the A2 exam", text: $newStep).textFieldStyle(.roundedBorder).onSubmit(addStep)
                Button("Add step", action: addStep).disabled(newStep.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addStep() {
        let t = newStep.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        goal.milestones.append(Milestone(title: t))
        newStep = ""
    }

    private func move(_ id: UUID, _ by: Int) {
        guard let i = goal.milestones.firstIndex(where: { $0.id == id }),
              goal.milestones.indices.contains(i + by) else { return }
        goal.milestones.swapAt(i, i + by)
    }

    private func save() {
        addStep()   // a typed but not yet added step counts
        goal.title = goal.title.trimmingCharacters(in: .whitespaces)
        goal.unit = goal.unit.trimmingCharacters(in: .whitespaces)
        goal.milestones = goal.milestones.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        goal.start = Calendar.current.startOfDay(for: goal.start)
        goal.deadline = hasDeadline ? Calendar.current.startOfDay(for: max(deadline, goal.start)) : nil
        if goal.kind != .tracked { goal.metric = nil }
        onSave(goal)
        dismiss()
    }
}

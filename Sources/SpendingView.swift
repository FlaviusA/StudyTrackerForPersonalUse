import SwiftUI

extension ExpenseCategory {
    var color: Color {
        switch self {
        case .food: return .orange
        case .entertainment: return .purple
        case .clothes: return .pink
        case .transport: return .blue
        case .education: return .indigo
        case .health: return .red
        case .home: return .brown
        case .gifts: return .mint
        case .coffee: return Color(red: 0.55, green: 0.38, blue: 0.24)
        case .other: return .gray
        }
    }
    var label: String { "\(emoji) \(title)" }
}

/// Reads "12", "12.5" or "12,50" (comma or dot as decimal separator). Nil for anything else or ≤ 0.
func parseLei(_ text: String) -> Double? {
    let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard let v = Double(t), v > 0, v.isFinite else { return nil }
    return (v * 100).rounded() / 100
}

struct SpendingView: View {
    @EnvironmentObject var store: Store
    @State private var month = Date().startOfMonth

    @State private var date = Date()
    @State private var amountText = ""
    @State private var category: ExpenseCategory = .food
    @State private var note = ""
    @State private var editing: Expense?

    private let cal = Calendar.current

    private var monthEnd: Date { cal.date(byAdding: .month, value: 1, to: month)! }
    private var monthExpenses: [Expense] {
        store.expenses.filter { $0.date >= month && $0.date < monthEnd }
    }
    private func total(_ items: [Expense]) -> Double { items.map(\.amount).reduce(0, +) }
    private func total(in interval: DateInterval) -> Double {
        total(store.expenses.filter { $0.date >= interval.start && $0.date < interval.end })
    }
    private var byCategory: [(category: ExpenseCategory, amount: Double)] {
        Dictionary(grouping: monthExpenses, by: \.category)
            .map { (category: $0.key, amount: total($0.value)) }
            .sorted { $0.amount > $1.amount }
    }
    private var byDay: [(day: Date, items: [Expense])] {
        Dictionary(grouping: monthExpenses) { cal.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        let now = Date()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.title2.bold()).frame(minWidth: 200)
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    Spacer()
                    Button("This month") { month = Date().startOfMonth }
                }

                addForm

                HStack(spacing: 12) {
                    InfoCard(title: "Today", value: formatLei(total(in: cal.dateInterval(of: .day, for: now)!)))
                    InfoCard(title: "This week", value: formatLei(total(in: cal.dateInterval(of: .weekOfYear, for: now)!)))
                    InfoCard(title: "This month", value: formatLei(total(in: cal.dateInterval(of: .month, for: now)!)))
                    InfoCard(title: "Shown month", value: formatLei(total(monthExpenses)), color: .green)
                }

                if monthExpenses.isEmpty {
                    Text("Nothing spent in \(month.formatted(.dateTime.month(.wide))).").foregroundStyle(.secondary)
                } else {
                    categorySection
                    Text("Expenses").font(.headline)
                    ForEach(byDay, id: \.day) { group in
                        HStack {
                            Text(group.day.formatted(date: .complete, time: .omitted)).font(.subheadline.bold())
                            Spacer()
                            Text(formatLei(total(group.items))).font(.subheadline.bold()).monospacedDigit()
                        }
                        .padding(.top, 4)
                        ForEach(group.items) { row($0) }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Spending")
        .toolbar { ToolbarItemGroup { ExportMenu() } }
        .sheet(item: $editing) { e in
            ExpenseSheet(expense: e,
                         onSave: { updated in
                             if let i = store.expenses.firstIndex(where: { $0.id == updated.id }) { store.expenses[i] = updated }
                         },
                         onDelete: { store.expenses.removeAll { $0.id == e.id } })
        }
    }

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Log money spent").font(.headline)
            HStack {
                DatePicker("Date", selection: $date, displayedComponents: .date).fixedSize()
                TextField("Amount", text: $amountText).textFieldStyle(.roundedBorder).frame(width: 110)
                    .onSubmit(add)
                Text("lei").foregroundStyle(.secondary)
                CategoryPicker(category: $category)
            }
            HStack {
                TextField("Note (optional), e.g. Kaufland, cinema", text: $note).textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add", action: add)
                    .buttonStyle(.borderedProminent)
                    .disabled(parseLei(amountText) == nil)
            }
            if !amountText.isEmpty && parseLei(amountText) == nil {
                Text("Enter an amount above 0, e.g. 25 or 12,50.").font(.caption).foregroundStyle(.red)
            }
        }
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var categorySection: some View {
        let sum = max(total(monthExpenses), 0.01)
        return VStack(alignment: .leading, spacing: 8) {
            Text("By category").font(.headline)
            ForEach(byCategory, id: \.category) { c in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(c.category.label)
                        Spacer()
                        Text(formatLei(c.amount)).monospacedDigit()
                        Text(String(format: "%.0f%%", c.amount / sum * 100))
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                    ProgressView(value: c.amount, total: sum).tint(c.category.color)
                }
            }
        }
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func row(_ e: Expense) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(e.category.color).frame(width: 4, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.category.label).font(.headline)
                if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(formatLei(e.amount)).monospacedDigit()
            Button { editing = e } label: { Image(systemName: "pencil") }.buttonStyle(.borderless).help("Edit")
            Button(role: .destructive) { store.expenses.removeAll { $0.id == e.id } } label: {
                Image(systemName: "trash")
            }.buttonStyle(.borderless).help("Delete")
        }
        .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { editing = e }
    }

    private func add() {
        guard let amount = parseLei(amountText) else { return }
        // Keep the time of day the entry was made, on the chosen day, so entries sort naturally.
        let t = cal.dateComponents([.hour, .minute, .second], from: Date())
        let when = cal.date(bySettingHour: t.hour ?? 12, minute: t.minute ?? 0, second: t.second ?? 0, of: date) ?? date
        store.expenses.append(Expense(date: when, amount: amount, category: category,
                                      note: note.trimmingCharacters(in: .whitespaces)))
        amountText = ""; note = ""
        if when < month || when >= monthEnd { month = when.startOfMonth }
    }

    private func shift(_ n: Int) { month = cal.date(byAdding: .month, value: n, to: month)! }
}

struct CategoryPicker: View {
    @Binding var category: ExpenseCategory
    var body: some View {
        Picker("Category", selection: $category) {
            ForEach(ExpenseCategory.allCases) { c in
                Text(c.label).tag(c).help(c.hint)
            }
        }
        .fixedSize()
        .help(category.hint)
    }
}

struct ExpenseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Expense
    @State private var amountText: String
    let onSave: (Expense) -> Void
    let onDelete: () -> Void

    init(expense: Expense, onSave: @escaping (Expense) -> Void, onDelete: @escaping () -> Void) {
        _draft = State(initialValue: expense)
        _amountText = State(initialValue: String(format: "%.2f", expense.amount))
        self.onSave = onSave; self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit expense").font(.title2.bold())
            DatePicker("Date", selection: $draft.date, displayedComponents: .date).fixedSize()
            HStack {
                TextField("Amount", text: $amountText).textFieldStyle(.roundedBorder).frame(width: 110)
                Text("lei").foregroundStyle(.secondary)
            }
            CategoryPicker(category: $draft.category)
            TextField("Note (optional)", text: $draft.note).textFieldStyle(.roundedBorder)
            HStack {
                Button("Delete", role: .destructive) { onDelete(); dismiss() }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    guard let a = parseLei(amountText) else { return }
                    draft.amount = a
                    draft.note = draft.note.trimmingCharacters(in: .whitespaces)
                    onSave(draft); dismiss()
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(parseLei(amountText) == nil)
            }
        }
        .padding(20).frame(width: 380)
    }
}

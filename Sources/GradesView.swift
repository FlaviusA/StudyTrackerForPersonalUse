import SwiftUI

extension Store {
    /// Weighted average for a subject, in percent.
    func gradeAverage(_ subject: String) -> Double? {
        let items = grades.filter { $0.subject == subject && $0.maxScore > 0 }
        let w = items.map(\.weight).reduce(0, +)
        guard w > 0 else { return nil }
        return items.map { $0.percent * $0.weight }.reduce(0, +) / w
    }
}

private func gradeText(_ pct: Double) -> String {
    String(format: "%.1f%%  ·  %.2f / 10", pct, pct / 10)
}

private func gradeColor(_ pct: Double) -> Color {
    pct >= 85 ? .green : pct >= 50 ? .orange : .red
}

struct GradesView: View {
    @EnvironmentObject var store: Store
    @State private var draft = GradeItem(subject: "", name: "", score: 0)
    @State private var editing: GradeItem?

    private var subjects: [String] {
        Array(Set(store.grades.map(\.subject))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var body: some View {
        let averages = subjects.compactMap { store.gradeAverage($0) }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    InfoCard(title: "Overall average", value: averages.isEmpty ? "–" : gradeText(averages.reduce(0, +) / Double(averages.count)),
                             color: averages.isEmpty ? .primary : gradeColor(averages.reduce(0, +) / Double(averages.count)))
                    InfoCard(title: "Subjects graded", value: "\(subjects.count)")
                    InfoCard(title: "Grades entered", value: "\(store.grades.count)")
                }
                GroupBox {
                    HStack(alignment: .bottom) {
                        GradeFields(grade: $draft, subjects: store.knownSubjects)
                        Button("Add") {
                            var g = draft
                            g.subject = g.subject.trimmingCharacters(in: .whitespaces)
                            g.name = g.name.trimmingCharacters(in: .whitespaces)
                            store.grades.append(g)
                            draft = GradeItem(subject: g.subject, name: "", score: 0, maxScore: g.maxScore, weight: 1)
                        }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.return)
                        .disabled(!draft.isValid)
                    }
                    .padding(6)
                } label: { Label("Add a grade", systemImage: "graduationcap") }
            }
            .padding()
            Divider()
            if store.grades.isEmpty {
                Spacer()
                Text("No grades yet. Weighted averages appear per subject once you add some.").foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(subjects, id: \.self) { subject in
                        Section {
                            ForEach(store.grades.filter { $0.subject == subject }.sorted { $0.date > $1.date }) { g in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(g.name.isEmpty ? "Grade" : g.name).font(.headline)
                                        Text(g.date.formatted(date: .abbreviated, time: .omitted) + " · weight \(formatGoalNumber(g.weight))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(formatGoalNumber(g.score)) / \(formatGoalNumber(g.maxScore))").monospacedDigit()
                                    Text(String(format: "%.0f%%", g.percent)).foregroundStyle(gradeColor(g.percent)).frame(width: 50, alignment: .trailing)
                                    Button { editing = g } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                                    Button(role: .destructive) { store.grades.removeAll { $0.id == g.id } } label: { Image(systemName: "trash") }
                                        .buttonStyle(.borderless)
                                }
                            }
                        } header: {
                            HStack {
                                Text(subject)
                                Spacer()
                                if let avg = store.gradeAverage(subject) {
                                    Text("Average " + gradeText(avg)).foregroundStyle(gradeColor(avg))
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Grades")
        .sheet(item: $editing) { g in
            GradeSheet(grade: g, subjects: store.knownSubjects) { saved in
                if let i = store.grades.firstIndex(where: { $0.id == saved.id }) { store.grades[i] = saved }
            }
        }
    }
}

extension GradeItem {
    var isValid: Bool {
        !subject.trimmingCharacters(in: .whitespaces).isEmpty && maxScore > 0 && score >= 0 && score <= maxScore && weight > 0
    }
}

struct GradeFields: View {
    @Binding var grade: GradeItem
    var subjects: [String]

    private func number(_ label: String, _ value: Binding<Double>, width: CGFloat = 56) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            TextField("", value: value, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: width)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Subject", text: $grade.subject).textFieldStyle(.roundedBorder).frame(minWidth: 160)
                if !subjects.isEmpty {
                    Menu {
                        ForEach(subjects, id: \.self) { s in Button(s) { grade.subject = s } }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).frame(width: 30)
                }
                TextField("What (e.g. Midterm, Lab 3)", text: $grade.name).textFieldStyle(.roundedBorder)
            }
            HStack(spacing: 14) {
                number("Score", $grade.score)
                number("out of", $grade.maxScore)
                number("Weight", $grade.weight, width: 48)
                DatePicker("Date", selection: $grade.date, displayedComponents: .date).fixedSize()
            }
            if grade.score > grade.maxScore {
                Text("The score is higher than the maximum.").font(.caption).foregroundStyle(.red)
            }
        }
    }
}

struct GradeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var grade: GradeItem
    var subjects: [String]
    var onSave: (GradeItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit grade").font(.title2.bold())
            GradeFields(grade: $grade, subjects: subjects)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { onSave(grade); dismiss() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return).disabled(!grade.isValid)
            }
        }
        .padding(20).frame(width: 560)
    }
}

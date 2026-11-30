import SwiftUI

struct Exam: Identifiable, Codable, Equatable {
    var id = UUID()
    var subject: String
    var title: String = ""
    var date: Date
    var targetHours: Double = 10
    var prepStart: Date = Calendar.current.startOfDay(for: Date())
    var notes: String = ""

    var displayTitle: String { title.isEmpty ? "\(subject) exam" : "\(subject) – \(title)" }
}

struct ExamPlan {
    let daysLeft: Int            // 0 = today
    let studiedHours: Double
    let remainingHours: Double
    let perDay: Double?          // hours per day still needed (nil on exam day or after)
    let expectedByNow: Double    // where a steady pace would be today
    let isPast: Bool
    var onTrack: Bool { studiedHours + 0.01 >= expectedByNow }
    var fraction: Double { (studiedHours + remainingHours) > 0 ? studiedHours / (studiedHours + remainingHours) : 1 }
}

extension Store {
    /// Study time logged under a subject (case-insensitive) in [from, to).
    func studiedSeconds(subject: String, from: Date, to: Date) -> Int {
        let key = subject.trimmingCharacters(in: .whitespaces).lowercased()
        return sessions.filter {
            $0.subject.trimmingCharacters(in: .whitespaces).lowercased() == key && $0.date >= from && $0.date < to
        }.map(\.seconds).reduce(0, +)
    }

    func plan(_ e: Exam, now: Date = Date()) -> ExamPlan {
        let cal = Calendar.current
        let examDay = cal.startOfDay(for: e.date), today = cal.startOfDay(for: now), prepDay = cal.startOfDay(for: e.prepStart)
        let daysLeft = cal.dateComponents([.day], from: today, to: examDay).day ?? 0
        let studied = Double(studiedSeconds(subject: e.subject, from: e.prepStart, to: e.date)) / 3600
        let remaining = max(e.targetHours - studied, 0)
        let totalDays = max(cal.dateComponents([.day], from: prepDay, to: examDay).day ?? 1, 1)
        let elapsed = min(max(cal.dateComponents([.day], from: prepDay, to: today).day ?? 0, 0), totalDays)
        return ExamPlan(daysLeft: daysLeft, studiedHours: studied, remainingHours: remaining,
                        perDay: daysLeft > 0 ? remaining / Double(daysLeft) : nil,
                        expectedByNow: e.targetHours * Double(elapsed) / Double(totalDays),
                        isPast: now > e.date)
    }

    var upcomingExams: [Exam] { exams.filter { $0.date > Date() }.sorted { $0.date < $1.date } }
}

func countdownText(_ days: Int) -> String {
    switch days {
    case ..<0: return "Done"
    case 0: return "Today"
    case 1: return "Tomorrow"
    default: return "In \(days) days"
    }
}

struct ExamsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Exam?
    @State private var isNew = false

    var body: some View {
        let upcoming = store.upcomingExams
        let past = store.exams.filter { $0.date <= Date() }.sorted { $0.date > $1.date }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if store.exams.isEmpty {
                    Text("Add an exam with a study-hours target. Study time you log under the same subject (Study Log or Pomodoro) counts toward it, and the app tells you how much to study each day.")
                        .foregroundStyle(.secondary)
                }
                if !upcoming.isEmpty {
                    Text("Upcoming").font(.headline)
                    ForEach(upcoming) { examCard($0) }
                }
                if !past.isEmpty {
                    Text("Past").font(.headline).padding(.top, 8)
                    ForEach(past) { e in
                        HStack {
                            Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                            VStack(alignment: .leading) {
                                Text(e.displayTitle)
                                Text(e.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Studied \(formatHM(Int(store.plan(e).studiedHours * 3600))) of \(formatGoalNumber(e.targetHours)) h")
                                .font(.caption).foregroundStyle(.secondary)
                            editButtons(e)
                        }
                        .padding(10).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Button { newExam() } label: { Label("Add exam", systemImage: "plus") }
            }
            .padding()
        }
        .navigationTitle("Exams")
        .toolbar { ToolbarItem { Button { newExam() } label: { Label("Add exam", systemImage: "plus") } } }
        .sheet(item: $editing) { e in
            ExamSheet(exam: e, isNew: isNew, subjects: store.knownSubjects) { saved in
                if let i = store.exams.firstIndex(where: { $0.id == saved.id }) { store.exams[i] = saved } else { store.exams.append(saved) }
            }
        }
    }

    private func newExam() {
        isNew = true
        let inTwoWeeks = Calendar.current.date(byAdding: .day, value: 14, to: Calendar.current.startOfDay(for: Date()))!
        editing = Exam(subject: "", date: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: inTwoWeeks)!)
    }

    private func editButtons(_ e: Exam) -> some View {
        HStack(spacing: 8) {
            Button { isNew = false; editing = e } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
            Button(role: .destructive) { store.exams.removeAll { $0.id == e.id } } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
        }
    }

    private func examCard(_ e: Exam) -> some View {
        let p = store.plan(e)
        let urgent = p.daysLeft <= 3
        return HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                if p.daysLeft >= 2 {
                    Text("\(p.daysLeft)").font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("days").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(countdownText(p.daysLeft)).font(.title2.bold())
                }
            }
            .frame(width: 90)
            .foregroundStyle(urgent ? Color.red : Color.primary)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(e.displayTitle).font(.headline)
                    Spacer()
                    editButtons(e)
                }
                Text(e.date.formatted(date: .complete, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                ProgressView(value: min(p.fraction, 1)).tint(p.remainingHours == 0 ? .green : (p.onTrack ? .accentColor : .orange))
                HStack {
                    Text("Studied \(formatHM(Int(p.studiedHours * 3600))) of \(formatGoalNumber(e.targetHours)) h")
                    Spacer()
                    if p.remainingHours == 0 {
                        Label("Target reached", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else if p.onTrack {
                        Label("On track", systemImage: "hand.thumbsup.fill").foregroundStyle(.green)
                    } else {
                        Label("Behind by \(formatHM(Int((p.expectedByNow - p.studiedHours) * 3600)))", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.callout)
                if let perDay = p.perDay, p.remainingHours > 0 {
                    Text("Study **\(formatHM(Int((perDay * 3600).rounded(.up))))** a day to reach your target (\(p.daysLeft) day\(p.daysLeft == 1 ? "" : "s") left).")
                        .font(.callout)
                }
                if !e.notes.isEmpty { Text(e.notes).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(urgent ? Color.red.opacity(0.5) : .clear, lineWidth: 1))
    }
}

struct ExamSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var exam: Exam
    let isNew: Bool
    var subjects: [String]
    var onSave: (Exam) -> Void

    private var valid: Bool {
        !exam.subject.trimmingCharacters(in: .whitespaces).isEmpty && exam.targetHours > 0 && exam.date > exam.prepStart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New exam" : "Edit exam").font(.title2.bold())
            HStack {
                TextField("Subject (same name as in your Study Log)", text: $exam.subject).textFieldStyle(.roundedBorder)
                if !subjects.isEmpty {
                    Menu {
                        ForEach(subjects, id: \.self) { s in Button(s) { exam.subject = s } }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).frame(width: 30)
                }
            }
            TextField("What (optional, e.g. Final, Midterm)", text: $exam.title).textFieldStyle(.roundedBorder)
            DatePicker("Exam date", selection: $exam.date, displayedComponents: [.date, .hourAndMinute]).fixedSize()
            HStack {
                Text("Study target")
                TextField("", value: $exam.targetHours, format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 70)
                Text("hours").foregroundStyle(.secondary)
            }
            DatePicker("Count study from", selection: $exam.prepStart, displayedComponents: .date).fixedSize()
            Text("Study sessions for this subject from this day until the exam count toward the target.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Notes (optional, e.g. chapters 1–6, room 204)", text: $exam.notes).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(isNew ? "Add" : "Save") {
                    exam.subject = exam.subject.trimmingCharacters(in: .whitespaces)
                    onSave(exam); dismiss()
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.return).disabled(!valid)
            }
        }
        .padding(20).frame(width: 480)
    }
}

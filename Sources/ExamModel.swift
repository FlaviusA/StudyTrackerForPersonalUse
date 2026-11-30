import Foundation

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


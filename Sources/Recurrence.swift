import SwiftUI

enum RepeatFrequency: String, Codable, CaseIterable, Identifiable {
    case daily, weekdays, weekly, biweekly, monthly, yearly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return "Every day"
        case .weekdays: return "Every weekday (Mon–Fri)"
        case .weekly: return "Every week"
        case .biweekly: return "Every 2 weeks"
        case .monthly: return "Every month"
        case .yearly: return "Every year"
        }
    }
    var short: String {
        switch self {
        case .daily: return "Daily"
        case .weekdays: return "Weekdays"
        case .weekly: return "Weekly"
        case .biweekly: return "Every 2 weeks"
        case .monthly: return "Monthly"
        case .yearly: return "Yearly"
        }
    }
}

struct Recurrence: Codable, Equatable {
    var frequency: RepeatFrequency
    var until: Date? = nil          // last day it can occur (inclusive)
    var seriesStart: Date? = nil    // first date of the series; keeps "31st of the month" style rules stable

    var summary: String {
        frequency.short + (until.map { " until " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "")
    }

    /// Whether a series that began at `start` has an occurrence on `day`.
    func occurs(on day: Date, start: Date) -> Bool {
        let cal = Calendar.current
        let d0 = cal.startOfDay(for: seriesStart ?? start), d = cal.startOfDay(for: day)
        guard d >= d0 else { return false }
        if let until, d > cal.startOfDay(for: until) { return false }
        func clampedDay(_ wanted: Int, in date: Date) -> Int {
            min(wanted, cal.range(of: .day, in: .month, for: date)!.count)
        }
        switch frequency {
        case .daily:
            return true
        case .weekdays:
            return !cal.isDateInWeekend(d)
        case .weekly:
            return cal.component(.weekday, from: d) == cal.component(.weekday, from: d0)
        case .biweekly:
            let days = cal.dateComponents([.day], from: d0, to: d).day ?? 0
            return days % 14 == 0
        case .monthly:
            return cal.component(.day, from: d) == clampedDay(cal.component(.day, from: d0), in: d)
        case .yearly:
            return cal.component(.month, from: d) == cal.component(.month, from: d0)
                && cal.component(.day, from: d) == clampedDay(cal.component(.day, from: d0), in: d)
        }
    }

    /// The first occurrence on a day after `date`'s day, keeping the time of day of `timeFrom`.
    func next(after date: Date, timeFrom: Date, start: Date) -> Date? {
        let cal = Calendar.current
        var d = cal.startOfDay(for: date)
        for _ in 0..<800 {
            d = cal.date(byAdding: .day, value: 1, to: d)!
            if let until, d > cal.startOfDay(for: until) { return nil }
            if occurs(on: d, start: start) { return withTime(of: timeFrom, on: d) }
        }
        return nil
    }
}

func withTime(of time: Date, on day: Date) -> Date {
    let cal = Calendar.current
    let t = cal.dateComponents([.hour, .minute, .second], from: time)
    return cal.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: t.second ?? 0, of: cal.startOfDay(for: day))!
}

extension CalendarEvent {
    /// This event as it appears on `day` (start/end moved to that day), or nil if it doesn't happen then.
    func occurrence(on day: Date) -> CalendarEvent? {
        let cal = Calendar.current
        guard let rec = recurrence else { return cal.isDate(start, inSameDayAs: day) ? self : nil }
        guard rec.occurs(on: day, start: start), !(skipped ?? []).contains(dayKey(day)) else { return nil }
        var e = self
        e.start = withTime(of: start, on: day)
        if let end { e.end = e.start.addingTimeInterval(end.timeIntervalSince(start)) }
        return e
    }

    /// Next occurrence starting now or later (for reminders of repeating events).
    func nextOccurrence(onOrAfter date: Date = Date()) -> Date? {
        guard let rec = recurrence else { return start }
        let cal = Calendar.current
        var d = cal.startOfDay(for: max(date, start))
        for _ in 0..<800 {
            if let o = occurrence(on: d), o.start >= date { return o.start }
            d = cal.date(byAdding: .day, value: 1, to: d)!
            if let until = rec.until, d > cal.startOfDay(for: until) { return nil }
        }
        return nil
    }
}

extension TaskItem {
    /// Future occurrences of a repeating open task on `day` (shown faded in the calendar).
    func projected(on day: Date) -> TaskItem? {
        let cal = Calendar.current
        guard !done, let rec = recurrence, cal.startOfDay(for: day) > cal.startOfDay(for: deadline),
              rec.occurs(on: day, start: deadline) else { return nil }
        var t = self
        t.deadline = withTime(of: deadline, on: day)
        return t
    }
}

/// "Repeat" picker with an optional end date.
struct RepeatPicker: View {
    @Binding var recurrence: Recurrence?
    var anchor: Date

    private var frequency: Binding<RepeatFrequency?> {
        Binding(get: { recurrence?.frequency },
                set: { f in
                    if let f { recurrence = Recurrence(frequency: f, until: recurrence?.until, seriesStart: recurrence?.seriesStart) }
                    else { recurrence = nil }
                })
    }
    private var hasEnd: Binding<Bool> {
        Binding(get: { recurrence?.until != nil },
                set: { on in
                    recurrence?.until = on ? Calendar.current.date(byAdding: .month, value: 3, to: anchor) : nil
                })
    }
    private var until: Binding<Date> {
        Binding(get: { recurrence?.until ?? anchor }, set: { recurrence?.until = $0 })
    }

    var body: some View {
        HStack(spacing: 10) {
            Picker("Repeat", selection: frequency) {
                Text("Never").tag(RepeatFrequency?.none)
                Divider()
                ForEach(RepeatFrequency.allCases) { Text($0.title).tag(Optional($0)) }
            }
            .fixedSize()
            if recurrence != nil {
                Toggle("Ends", isOn: hasEnd)
                if recurrence?.until != nil {
                    DatePicker("", selection: until, in: anchor..., displayedComponents: .date).labelsHidden().fixedSize()
                }
            }
        }
    }
}

/// Compact repeat badge, e.g. "↻ Weekly".
struct RepeatBadge: View {
    let recurrence: Recurrence
    var body: some View {
        Label(recurrence.summary, systemImage: "arrow.triangle.2.circlepath")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

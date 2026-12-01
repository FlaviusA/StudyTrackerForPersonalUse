import Foundation
import UserNotifications

/// Local notifications: Pomodoro phase end, daily study nudge, wasted-time limit, goal reached.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private var pending: DispatchWorkItem?

    // Settings (shared with the Settings window via @AppStorage keys).
    static let kPomodoro = "notif.pomodoro", kNudge = "notif.nudge", kNudgeMinutes = "notif.nudgeMinutes",
               kWaste = "notif.waste", kGoals = "notif.goals", kExams = "notif.exams", kWeekly = "notif.weekly",
               kTimeBox = "notif.timebox"

    private func enabled(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
    var nudgeMinutes: Int { defaults.object(forKey: Self.kNudgeMinutes) as? Int ?? 20 * 60 }

    func start() {
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Show banners even while the app is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    private func send(id: String, title: String, body: String, trigger: UNNotificationTrigger? = nil, sound: Bool = true) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        if sound { c.sound = .default }
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }

    func sendTest() {
        send(id: "test-\(UUID().uuidString)", title: "levelUpYourLife", body: "Notifications are working.")
    }

    // MARK: Pomodoro

    func schedulePomodoro(at end: Date, finished: String, next: String) {
        cancelPomodoro()
        guard enabled(Self.kPomodoro) else { return }
        // No sound: the app already plays the chosen alarm sound.
        send(id: "pomodoro", title: "\(finished) finished", body: "Time for: \(next).",
             trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(end.timeIntervalSinceNow, 1), repeats: false),
             sound: false)
    }

    // MARK: Task time boxes

    func scheduleTimeBox(at end: Date, task: String) {
        cancelTimeBox()
        guard enabled(Self.kTimeBox) else { return }
        send(id: "timebox", title: "Time box over: \(task)",
             body: "You've used the time you estimated. Wrap up, or keep going and adjust the estimate.",
             trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(end.timeIntervalSinceNow, 1), repeats: false))
    }

    func cancelTimeBox() {
        center.removePendingNotificationRequests(withIdentifiers: ["timebox"])
    }

    func cancelPomodoro() {
        center.removePendingNotificationRequests(withIdentifiers: ["pomodoro"])
    }

    // MARK: Data-driven notifications

    /// Re-evaluates nudges, limits and goals. Debounced, because data saves happen in bursts.
    func refresh(store: Store) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self, weak store] in
            guard let self, let store else { return }
            self.scheduleNudges(store)
            self.checkWaste(store)
            self.checkGoals(store)
            self.scheduleExams(store)
            self.scheduleWeeklyReview()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func scheduleNudges(_ store: Store) {
        let cal = Calendar.current
        let ids = (0..<8).map { "nudge-\(dayKey(cal.date(byAdding: .day, value: $0, to: Date())!))" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard enabled(Self.kNudge) else { return }
        let today = cal.startOfDay(for: Date())
        for off in 0..<7 {
            let day = cal.date(byAdding: .day, value: off, to: today)!
            guard let fire = cal.date(byAdding: .minute, value: nudgeMinutes, to: day), fire > Date() else { continue }
            if off == 0, store.value(.studyTime, in: store.interval(.day)) > 0 { continue }   // already studied today
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            send(id: "nudge-\(dayKey(day))", title: "No study logged today",
                 body: "Even one 25-minute Pomodoro counts. Open levelUpYourLife to start one.",
                 trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        }
    }

    private func scheduleExams(_ store: Store) {
        let exams = store.upcomingExams
        let on = enabled(Self.kExams)
        center.getPendingNotificationRequests { [weak self] reqs in
            guard let self else { return }
            self.center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("exam-") })
            guard on else { return }
            let cal = Calendar.current
            for e in exams {
                for daysBefore in [7, 1] {
                    let day = cal.date(byAdding: .day, value: -daysBefore, to: cal.startOfDay(for: e.date))!
                    guard let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > Date() else { continue }
                    let p = store.plan(e)
                    let body = p.remainingHours > 0
                        ? "\(formatHM(Int(p.remainingHours * 3600))) of study left to reach your \(formatGoalNumber(e.targetHours)) h target."
                        : "You've reached your study target. Good luck!"
                    self.send(id: "exam-\(e.id.uuidString)-\(daysBefore)",
                              title: "\(e.displayTitle) \(daysBefore == 1 ? "tomorrow" : "in one week")",
                              body: body,
                              trigger: UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false))
                }
            }
        }
    }

    private func scheduleWeeklyReview() {
        center.removePendingNotificationRequests(withIdentifiers: ["weekly-review"])
        guard enabled(Self.kWeekly) else { return }
        send(id: "weekly-review", title: "Your weekly review is ready",
             body: "See how your week went and plan the next one: Life → Weekly Review.",
             trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 19, minute: 0, weekday: 1), repeats: true))
    }

    private func checkWaste(_ store: Store) {
        guard enabled(Self.kWaste) else { return }
        let limitHours = defaults.object(forKey: "audit.goalHours") as? Int ?? 7
        guard limitHours > 0 else { return }
        let week = store.interval(.week)
        let used = store.value(.wastedLimit, in: week)
        for pct in [80, 100] where used >= Double(limitHours) * Double(pct) / 100 {
            let key = "notif.sent.waste.\(dayKey(week.start)).\(pct)"
            guard !defaults.bool(forKey: key) else { continue }
            defaults.set(true, forKey: key)
            send(id: key, title: pct == 100 ? "Weekly wasted-time limit reached" : "80% of your wasted-time limit used",
                 body: String(format: "%.1f h of %d h wasted this week.", used, limitHours))
        }
    }

    private func checkGoals(_ store: Store) {
        guard enabled(Self.kGoals) else { return }
        for g in store.goals where !g.metric.isLimit {
            let p = store.progress(g)
            guard p.done else { continue }
            let key = "notif.sent.goal.\(g.id.uuidString).\(dayKey(store.interval(g.period).start))"
            guard !defaults.bool(forKey: key) else { continue }
            defaults.set(true, forKey: key)
            send(id: key, title: "Goal reached 🎉",
                 body: "\(g.period.title) \(g.metric.title.lowercased()): \(formatGoalNumber(p.value)) / \(formatGoalNumber(g.target)) \(g.metric.unit)")
        }
    }
}

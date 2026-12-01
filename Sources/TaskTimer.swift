import Foundation

extension Store {
    static let kTaskTimeCountsAsStudy = "tasks.countAsStudy"

    /// Starts working on a task (stops any other running task first) and schedules the time-box alert.
    @MainActor
    func startTask(_ id: UUID) {
        for other in tasks where other.startedAt != nil && other.id != id { stopTask(other.id) }
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].startedAt == nil else { return }
        let now = Date()
        tasks[i].startedAt = now
        if let est = tasks[i].estimate {
            let left = est - (tasks[i].spent ?? 0)
            if left > 0 { Notifier.shared.scheduleTimeBox(at: now.addingTimeInterval(TimeInterval(left)), task: tasks[i].title) }
        }
    }

    /// Stops the timer, adds the time to the task and (if enabled) logs it as a study session.
    @MainActor
    func stopTask(_ id: UUID) {
        guard let i = tasks.firstIndex(where: { $0.id == id }), let start = tasks[i].startedAt else { return }
        let elapsed = max(Int(Date().timeIntervalSince(start)), 0)
        tasks[i].spent = (tasks[i].spent ?? 0) + elapsed
        tasks[i].startedAt = nil
        Notifier.shared.cancelTimeBox()
        let countsAsStudy = UserDefaults.standard.object(forKey: Self.kTaskTimeCountsAsStudy) as? Bool ?? true
        if countsAsStudy && elapsed >= 60 {
            let t = tasks[i]
            sessions.append(StudySession(date: start, subject: t.subject.isEmpty ? t.title : t.subject,
                                         seconds: elapsed, notes: "Task: \(t.title)"))
        }
    }

    var runningTask: TaskItem? { tasks.first { $0.startedAt != nil } }

    /// Changes a task's estimate; if it's running, the time-box alert moves too.
    @MainActor
    func setEstimate(_ id: UUID, _ seconds: Int?) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].estimate = seconds
        guard tasks[i].startedAt != nil else { return }
        let left = (seconds ?? 0) - tasks[i].spentNow()
        if seconds != nil, left > 0 {
            Notifier.shared.scheduleTimeBox(at: Date().addingTimeInterval(TimeInterval(left)), task: tasks[i].title)
        } else {
            Notifier.shared.cancelTimeBox()
        }
    }
}

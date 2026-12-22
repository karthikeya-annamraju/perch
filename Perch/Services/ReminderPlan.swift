import Foundation

struct Reminder: Equatable {
    let taskID: UUID
    let date: Date
    let title: String
    let body: String

    var id: String { "\(taskID.uuidString)|\(Int(date.timeIntervalSince1970))" }

    static func taskID(from id: String) -> UUID? {
        id.split(separator: "|").first.flatMap { UUID(uuidString: String($0)) }
    }
}

/// Works out which reminders should be waiting. Only tasks with a time get one.
struct ReminderPlan {
    var calendar = Calendar.current
    var locale = Locale.current
    /// macOS only keeps a limited number waiting, so the soonest win.
    var limit = 60
    /// Repeating tasks queue a few ahead, so ignoring one day's reminder doesn't silence the next.
    var repeatsAhead = 3

    func reminders(for tasks: [TaskSnapshot], now: Date) -> [Reminder] {
        let all = tasks.filter { $0.completedAt == nil }.flatMap { reminders(for: $0, now: now) }
        return Array(all.sorted { $0.date < $1.date }.prefix(limit))
    }

    private func reminders(for task: TaskSnapshot, now: Date) -> [Reminder] {
        guard let schedule = task.schedule, schedule.hasTime else { return [] }
        let text = DueText(calendar: calendar, locale: locale)
        var result: [Reminder] = []
        if let snooze = task.snoozedUntil, snooze > now {
            result.append(Reminder(taskID: task.id, date: snooze, title: task.title, body: "Was due \(text.time(schedule.date))"))
        }
        var next: Schedule? = schedule.date > now ? schedule : schedule.next(after: now, calendar: calendar)
        for _ in 0..<(schedule.repeats == nil ? 1 : repeatsAhead) {
            guard let due = next else { break }
            result.append(Reminder(taskID: task.id, date: due.date, title: task.title, body: "Due \(text.time(due.date))"))
            next = due.next(after: now, calendar: calendar)
        }
        return result
    }
}

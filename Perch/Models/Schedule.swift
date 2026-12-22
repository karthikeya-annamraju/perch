import Foundation

enum RepeatRule: String, CaseIterable {
    case daily, weekdays, weekly, monthly

    var label: String {
        switch self {
        case .daily: "every day"
        case .weekdays: "every weekday"
        case .weekly: "every week"
        case .monthly: "every month"
        }
    }
}

/// When a task is due. Without a time, `date` is noon that day, so a small time zone change can't shift the day.
struct Schedule: Equatable {
    var date: Date
    var hasTime = false
    var repeats: RepeatRule?
    /// Day of the month a monthly task belongs to, so the 31st returns to the 31st after February.
    var repeatDay: Int?

    static func day(_ day: Date, calendar: Calendar) -> Schedule {
        Schedule(date: calendar.noon(on: day))
    }

    func isOverdue(at now: Date, calendar: Calendar) -> Bool {
        hasTime ? date < now : calendar.startOfDay(for: date) < calendar.startOfDay(for: now)
    }

    /// Same time and repeat, on another day.
    func moved(to day: Date, calendar: Calendar) -> Schedule {
        var copy = self
        if hasTime {
            let time = calendar.dateComponents([.hour, .minute], from: date)
            copy.date = calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: day) ?? day
        } else {
            copy.date = calendar.noon(on: day)
        }
        if repeats == .monthly { copy.repeatDay = calendar.component(.day, from: day) }
        return copy
    }

    /// The next occurrence that hasn't already passed. Missed ones are skipped rather than piling up.
    func next(after now: Date, calendar: Calendar) -> Schedule? {
        guard let repeats else { return nil }
        var result = self
        repeat {
            guard let date = step(result.date, by: repeats, calendar: calendar) else { return nil }
            result.date = date
        } while result.isOverdue(at: now, calendar: calendar)
        return result
    }

    private func step(_ date: Date, by rule: RepeatRule, calendar: Calendar) -> Date? {
        switch rule {
        case .daily:
            return calendar.date(byAdding: .day, value: 1, to: date)
        case .weekly:
            return calendar.date(byAdding: .day, value: 7, to: date)
        case .weekdays:
            var next = date
            repeat {
                guard let day = calendar.date(byAdding: .day, value: 1, to: next) else { return nil }
                next = day
            } while !calendar.isWeekday(next)
            return next
        case .monthly:
            guard let next = calendar.date(byAdding: .month, value: 1, to: date),
                  let length = calendar.range(of: .day, in: .month, for: next)?.count else { return nil }
            let wanted = min(repeatDay ?? calendar.component(.day, from: date), length)
            return calendar.date(byAdding: .day, value: wanted - calendar.component(.day, from: next), to: next)
        }
    }
}

extension Calendar {
    func noon(on day: Date) -> Date { date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day }

    /// Monday to Friday everywhere. The system's own weekend varies by region: in India it is only Sunday.
    func isWeekday(_ date: Date) -> Bool { (2...6).contains(component(.weekday, from: date)) }

    func days(from start: Date, to end: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: start), to: startOfDay(for: end)).day ?? 0
    }
}

enum TaskSection: Int, CaseIterable {
    case overdue, today, tomorrow, week, later, undated

    init(_ schedule: Schedule?, now: Date, calendar: Calendar) {
        guard let schedule else { self = .undated; return }
        if schedule.isOverdue(at: now, calendar: calendar) { self = .overdue; return }
        switch calendar.days(from: now, to: schedule.date) {
        case ...0: self = .today
        case 1: self = .tomorrow
        case 2...7: self = .week
        default: self = .later
        }
    }

    var title: String {
        switch self {
        case .overdue: "Overdue"
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .week: "Next 7 days"
        case .later: "Later"
        case .undated: "No date"
        }
    }
}

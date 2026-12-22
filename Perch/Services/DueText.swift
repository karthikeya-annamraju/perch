import Foundation

/// Turns due dates into short, friendly text.
struct DueText {
    var calendar = Calendar.current
    var locale = Locale.current

    /// For a row. Leaves out whatever the section heading already says.
    func short(_ schedule: Schedule, now: Date) -> String? {
        let date = schedule.date
        switch TaskSection(schedule, now: now, calendar: calendar) {
        case .overdue:
            let days = calendar.days(from: date, to: now)
            if days > 0 { return days == 1 ? "1 day late" : "\(days) days late" }
            let minutes = Int(now.timeIntervalSince(date) / 60)
            return minutes < 1 ? "now" : minutes < 60 ? "\(minutes) min late" : "\(minutes / 60) hr late"
        case .today:
            guard schedule.hasTime else { return nil }
            let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
            return minutes <= 60 ? "in \(minutes) min" : time(date)
        case .tomorrow:
            return schedule.hasTime ? time(date) : nil
        case .week:
            return weekday(date) + (schedule.hasTime ? " \(time(date))" : "")
        case .later:
            return dayAndMonth(date, now: now)
        case .undated:
            return nil
        }
    }

    /// Stands on its own, for the preview beside the text field.
    func full(_ schedule: Schedule, now: Date) -> String {
        let day = switch calendar.days(from: now, to: schedule.date) {
        case 0: "Today"
        case 1: "Tomorrow"
        case 2...6: weekday(schedule.date)
        default: dayAndMonth(schedule.date, now: now)
        }
        return schedule.hasTime ? "\(day), \(time(schedule.date))" : day
    }

    func time(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let is12Hour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? true
        let onTheHour = calendar.component(.minute, from: date) == 0
        return date.formatted(is12Hour && onTheHour ? style.hour() : style.hour().minute())
    }

    private func weekday(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated))
    }

    private func dayAndMonth(_ date: Date, now: Date) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return date.formatted(sameYear || calendar.days(from: now, to: date) < 180 ? style : style.year())
    }
}

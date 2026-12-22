import Foundation

struct ParsedTask: Equatable {
    var title: String
    var schedule: Schedule?
    /// False when only a time was given, so an edit can keep the task's existing day.
    var namesDay = false
    var listName: String?
    var priority: Priority?
}

/// Finds a due date in a typed sentence: "Pay rent tomorrow 6pm", "Gym every monday at 7".
///
/// Works in passes. Each recognised phrase is swapped for a marker, so later passes can tell what sits next to a date,
/// and whatever is left at the end is the title.
struct DateParser {
    var calendar = Calendar.current
    var locale = Locale.current

    func parse(_ text: String, now: Date) -> ParsedTask {
        var pass = Pass(text: text, now: now, calendar: calendar, dayFirst: isDayFirst)
        return pass.run()
    }

    private var isDayFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: locale) ?? "d/M"
        return (format.firstIndex(of: "d") ?? format.startIndex) < (format.firstIndex(of: "M") ?? format.endIndex)
    }
}

private struct Pass {
    static let mark = "\u{1}"
    static let atEnd = #"(?=\s*(?:\x01\s*)*$)"#
    static let lead = #"(?:\b(?:due|on|by|from|starting)\s+){0,2}"#
    static let fullDays = "sunday|monday|tuesday|wednesday|thursday|friday|saturday"
    static let shortDays = "sun|mon|tues?|wed|thu(?:rs?)?|fri|sat"
    static let months = "jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?"

    enum HalfDay { case am, pm }

    let original: String
    let now: Date
    let calendar: Calendar
    let dayFirst: Bool

    var text: String
    var day: Date?
    var exact: Date?
    var time: (hour: Int, minute: Int)?
    var timeIsGuess = false
    var half: HalfDay?
    var fallbackHour: Int?
    var repeats: RepeatRule?
    var namesDay = false

    init(text: String, now: Date, calendar: Calendar, dayFirst: Bool) {
        original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = original
        self.now = now
        self.calendar = calendar
        self.dayFirst = dayFirst
    }

    mutating func run() -> ParsedTask {
        findRepeat()
        findRelative()
        findNamedDay()
        findMonthDate()
        findWeekday()
        findNumericDate()
        findTime()
        findPartOfDay()
        findTrailingRepeat()

        let title = text.replacingOccurrences(of: Self.mark, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;-–—"))
        // "Friday" on its own is a title, not a date with nothing to do.
        guard !title.isEmpty, let schedule = makeSchedule() else { return ParsedTask(title: original) }
        return ParsedTask(title: title, schedule: schedule, namesDay: namesDay)
    }

    // MARK: Building the result

    private func makeSchedule() -> Schedule? {
        if let exact { return Schedule(date: exact, hasTime: true) }
        guard day != nil || time != nil || fallbackHour != nil || repeats != nil else { return nil }

        var clock = time ?? fallbackHour.map { ($0, 0) }
        if timeIsGuess, let guess = clock { clock = (resolve(hour: guess.0), guess.1) }

        let base = day ?? now
        var schedule = Schedule.day(base, calendar: calendar)
        if let clock, let date = calendar.date(bySettingHour: clock.0, minute: clock.1, second: 0, of: base) {
            // "at 8" typed at 10 in the morning means this evening.
            if timeIsGuess, half == nil, clock.0 < 12, date < now, calendar.isDate(base, inSameDayAs: now),
               let evening = calendar.date(byAdding: .hour, value: 12, to: date), evening > now {
                schedule = Schedule(date: evening, hasTime: true)
            } else {
                schedule = Schedule(date: date, hasTime: true)
            }
        }
        schedule.repeats = repeats
        if repeats == .monthly { schedule.repeatDay = calendar.component(.day, from: schedule.date) }

        if repeats == .weekdays, !calendar.isWeekday(schedule.date) {
            return schedule.next(after: now, calendar: calendar)
        }
        if !namesDay, schedule.isOverdue(at: now, calendar: calendar) {
            if repeats != nil { return schedule.next(after: now, calendar: calendar) }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: schedule.date) { schedule.date = tomorrow }
        }
        return schedule
    }

    /// An hour with no am or pm: 1 to 6 means afternoon, 7 to 11 means morning, unless the sentence says otherwise.
    private func resolve(hour: Int) -> Int {
        switch half {
        case .am: hour == 12 ? 0 : hour
        case .pm: hour < 12 ? hour + 12 : hour
        case nil: (1...6).contains(hour) ? hour + 12 : hour
        }
    }

    // MARK: Passes

    private mutating func findRepeat() {
        take(#"\bevery\s*(day|weekday|week|month|morning|evening|night|\#(Self.fullDays)|\#(Self.shortDays))\b"#) { me, m in
            switch m[1] {
            case "day": me.repeats = .daily
            case "weekday": me.repeats = .weekdays
            case "week": me.repeats = .weekly
            case "month": me.repeats = .monthly
            case "morning", "evening", "night":
                me.repeats = .daily
                me.setPartOfDay(m[1])
            default:
                me.repeats = .weekly
                me.day = me.next(weekday: m[1], includingToday: true)
            }
            return true
        }
    }

    private mutating func findRelative() {
        take(#"\bin\s+(\d{1,3}|an?)\s+(min(?:ute)?s?|h(?:ou)?rs?|days?|weeks?|months?)\b"#) { me, m in
            let count = Int(m[1]) ?? 1
            let unit: Calendar.Component = switch m[2].prefix(2) {
            case "mi": .minute
            case "da": .day
            case "we": .day
            case "mo": .month
            default: .hour
            }
            let value = m[2].hasPrefix("we") ? count * 7 : count
            guard let date = me.calendar.date(byAdding: unit, value: value, to: me.now) else { return false }
            if unit == .minute || unit == .hour { me.exact = date } else { me.day = date }
            me.namesDay = true
            return true
        }
    }

    private mutating func findNamedDay() {
        let words = #"day after tomorrow|today|tonight|tomorrow|tmrw|tmr|next week|next month|(?:this |the )?weekend"#
        take(#"\#(Self.lead)\b(\#(words))\b(?!['’]s)"#) { me, m in
            guard me.day == nil else { return false }
            switch m[1] {
            case "today": me.day = me.now
            case "tonight":
                me.day = me.now
                me.setPartOfDay("night")
            case "tomorrow", "tmrw", "tmr": me.day = me.adding(1)
            case "day after tomorrow": me.day = me.adding(2)
            case "next week": me.day = me.next(weekday: "monday", includingToday: false)
            case "next month": me.day = me.calendar.date(byAdding: .month, value: 1, to: me.now)
            default: me.day = me.next(weekday: "saturday", includingToday: true)
            }
            me.namesDay = true
            return true
        }
    }

    private mutating func findMonthDate() {
        let day = #"(\d{1,2})(?:st|nd|rd|th)?"#
        take(#"\#(Self.lead)\b\#(day)\s+(\#(Self.months))\b(?:,?\s+(20\d\d))?"#) { me, m in
            me.setDate(day: m[1], month: m[2], year: m[3])
        }
        take(#"\#(Self.lead)\b(\#(Self.months))\s+\#(day)\b(?!:)(?:,?\s+(20\d\d))?"#) { me, m in
            me.setDate(day: m[2], month: m[1], year: m[3])
        }
    }

    private mutating func findWeekday() {
        let short = Self.shortDays
        let patterns = [
            #"\#(Self.lead)(?<!\blast )\b(?:(next|this)\s+)?(\#(Self.fullDays))\b(?!['’]s)"#,
            // "sun" and "sat" are also ordinary words, so short names need a hint that a day is meant.
            #"\b(?:(?:due|on|by)\s+)+(?:(next|this)\s+)?(\#(short))\b"#,
            #"\b(next|this)\s+(\#(short))\b"#,
            #"\b()(\#(short))\b(?=\s+(?:at\s+)?\d{1,2}(?::\d\d)?\s*(?:am|pm)\b)"#,
            #"\b()(\#(short))\b\#(Self.atEnd)"#,
        ]
        for pattern in patterns {
            take(pattern) { me, m in
                guard me.day == nil, let date = me.next(weekday: m[2], includingToday: false) else { return false }
                me.day = m[1] == "next" ? me.inFollowingWeek(date) : date
                me.namesDay = true
                return true
            }
        }
    }

    /// Slashed dates need "on", "by" or a year, so "24/7" and "1/2 cup" are left alone.
    private mutating func findNumericDate() {
        for pattern in [#"\b(?:due|on|by)\s+(\d{1,2})/(\d{1,2})(?:/(20\d\d))?\b"#, #"\b(\d{1,2})/(\d{1,2})/(20\d\d)\b"#] {
            take(pattern) { me, m in
                me.setDate(day: me.dayFirst ? m[1] : m[2], month: me.dayFirst ? m[2] : m[1], year: m[3])
            }
        }
    }

    private mutating func findTime() {
        guard exact == nil else { return }
        let lead = #"(?:\b(?:at|by)\s+|@\s*)?"#
        take(#"\#(lead)\b(\d{1,2})(?:[:.](\d\d))?\s*(am|pm)\b"#) { me, m in
            guard let hour = Int(m[1]), (1...12).contains(hour), let minute = Int(m[2].isEmpty ? "0" : m[2]), minute < 60 else { return false }
            me.time = (m[3] == "am" ? hour % 12 : hour % 12 + 12, minute)
            return true
        }
        take(#"\#(lead)\b(\d{1,2}):(\d\d)\b"#) { me, m in
            guard me.time == nil, let hour = Int(m[1]), hour < 24, let minute = Int(m[2]), minute < 60 else { return false }
            me.time = (hour, minute)
            me.timeIsGuess = hour <= 12 && !m[1].hasPrefix("0")
            return true
        }
        take(#"\bat\s+(\d{1,2})\b(?=\s*(?:\x01|$|(?:in the|this)\s+(?:morning|afternoon|evening)))"#) { me, m in
            guard me.time == nil, let hour = Int(m[1]), hour < 24 else { return false }
            me.time = (hour, 0)
            me.timeIsGuess = (1...12).contains(hour)
            return true
        }
        take(#"(?:\b(?:at|by)\s+noon\b|\bnoon\b\#(Self.atEnd))"#) { me, _ in
            guard me.time == nil else { return false }
            me.time = (12, 0)
            return true
        }
    }

    /// "tomorrow morning" and "in the evening" count. "Morning run" doesn't.
    private mutating func findPartOfDay() {
        guard exact == nil else { return }
        take(#"(?:\b(?:in the|this)\s+|(?<=\x01)\s+)(morning|afternoon|evening|night)\b"#) { me, m in
            me.setPartOfDay(m[1])
            return true
        }
    }

    /// Only at the end, so "Write weekly report" stays a title.
    private mutating func findTrailingRepeat() {
        guard repeats == nil else { return }
        take(#"\b(daily|weekdays|weekly|monthly)\b\#(Self.atEnd)"#) { me, m in
            me.repeats = RepeatRule(rawValue: m[1])
            return true
        }
    }

    // MARK: Helpers

    private mutating func setPartOfDay(_ name: String) {
        half = name == "morning" ? .am : .pm
        fallbackHour = switch name {
        case "morning": 9
        case "afternoon": 15
        case "evening": 18
        default: 20
        }
    }

    private mutating func setDate(day dayText: String, month: String, year yearText: String) -> Bool {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard day == nil, let number = Int(dayText),
              let month = Int(month) ?? names.firstIndex(of: String(month.prefix(3))).map({ $0 + 1 }) else { return false }
        let thisYear = calendar.component(.year, from: now)
        // Look ahead as far as the next leap year, for 29 February.
        for year in Int(yearText).map({ $0...$0 }) ?? thisYear...(thisYear + 8) {
            let parts = DateComponents(year: year, month: month, day: number, hour: 12)
            guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { continue }
            // A date with its year written out is taken literally, even in the past.
            if !yearText.isEmpty || calendar.days(from: now, to: date) >= 0 {
                day = date
                namesDay = true
                return true
            }
        }
        return false
    }

    private func adding(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: now) }

    private func next(weekday name: String, includingToday: Bool) -> Date? {
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        guard let index = names.firstIndex(of: String(name.prefix(3))) else { return nil }
        let ahead = (index + 1 - calendar.component(.weekday, from: now) + 7) % 7
        return adding(ahead == 0 && !includingToday ? 7 : ahead)
    }

    /// "next friday" means the Friday of next week, counting weeks from Monday.
    private func inFollowingWeek(_ date: Date) -> Date? {
        let sinceMonday = (calendar.component(.weekday, from: now) + 5) % 7
        let isThisWeek = calendar.days(from: now, to: date) < 7 - sinceMonday
        return isThisWeek ? calendar.date(byAdding: .day, value: 7, to: date) : date
    }

    /// Replaces the first match with a marker, if `use` accepts it. Missing groups arrive as "".
    private mutating func take(_ pattern: String, _ use: (inout Pass, [String]) -> Bool) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            assertionFailure("Bad pattern: \(pattern)")
            return
        }
        let source = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return }
        let groups = (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : source.substring(with: range).lowercased()
        }
        if use(&self, groups) { text = source.replacingCharacters(in: match.range, with: " \(Self.mark) ") }
    }
}

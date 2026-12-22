import Foundation
import Testing
@testable import Perch

/// Tuesday 22 December 2026, 10:00 in India.
let testCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    calendar.locale = Locale(identifier: "en_IN")
    return calendar
}()

func at(_ text: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = testCalendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
}

func describe(_ date: Date, time: Bool) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = testCalendar.timeZone
    formatter.dateFormat = time ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"
    return formatter.string(from: date)
}

struct DateParserTests {
    let parser = DateParser(calendar: testCalendar, locale: Locale(identifier: "en_IN"))
    let now = at("2026-12-22 10:00")

    @Test(arguments: [
        ("Pay rent tomorrow 6pm", "Pay rent", "2026-12-23 18:00"),
        ("Pay rent tomorrow", "Pay rent", "2026-12-23"),
        ("Call bank today at 5", "Call bank", "2026-12-22 17:00"),
        ("Call bank at 8", "Call bank", "2026-12-22 20:00"),
        ("Call bank tomorrow at 8", "Call bank", "2026-12-23 08:00"),
        ("Standup 9am", "Standup", "2026-12-23 09:00"),
        ("Standup 9:30 am tomorrow", "Standup", "2026-12-23 09:30"),
        ("Train 17:45", "Train", "2026-12-22 17:45"),
        ("Flight tomorrow 05:30", "Flight", "2026-12-23 05:30"),
        ("tomorrow morning call Sam", "call Sam", "2026-12-23 09:00"),
        ("Movie tonight", "Movie", "2026-12-22 20:00"),
        ("Movie at 9 tonight", "Movie", "2026-12-22 21:00"),
        ("Lunch friday noon", "Lunch", "2026-12-25 12:00"),
        ("Send report by Friday", "Send report", "2026-12-25"),
        ("Send report next friday", "Send report", "2027-01-01"),
        ("Dentist tuesday", "Dentist", "2026-12-29"),
        ("Dentist on sat", "Dentist", "2026-12-26"),
        ("Dentist sat 4pm", "Dentist", "2026-12-26 16:00"),
        ("Clean up this weekend", "Clean up", "2026-12-26"),
        ("Plan trip next week", "Plan trip", "2026-12-28"),
        ("Renew passport 14 jan", "Renew passport", "2027-01-14"),
        ("Renew passport on Jan 14th at 3pm", "Renew passport", "2027-01-14 15:00"),
        ("Taxes 31 march 2028", "Taxes", "2028-03-31"),
        ("Party on 25/12", "Party", "2026-12-25"),
        ("Check oven in 20 minutes", "Check oven", "2026-12-22 10:20"),
        ("Follow up in 2 weeks", "Follow up", "2027-01-05"),
        ("Follow up day after tomorrow", "Follow up", "2026-12-24"),
    ])
    func finds(_ text: String, _ title: String, _ due: String) throws {
        let result = parser.parse(text, now: now)
        let schedule = try #require(result.schedule)
        #expect(result.title == title)
        #expect(schedule.hasTime == due.contains(":"))
        #expect(describe(schedule.date, time: schedule.hasTime) == due)
        #expect(schedule.repeats == nil)
    }

    @Test(arguments: [
        ("Gym every day at 7", "Gym", RepeatRule.daily, "2026-12-22 19:00"),
        ("Water plants every day", "Water plants", .daily, "2026-12-22"),
        ("Journal every night", "Journal", .daily, "2026-12-22 20:00"),
        ("Standup every weekday 9am", "Standup", .weekdays, "2026-12-23 09:00"),
        ("Bins every monday", "Bins", .weekly, "2026-12-28"),
        ("Yoga every tuesday 6pm", "Yoga", .weekly, "2026-12-22 18:00"),
        ("Yoga every tuesday 8am", "Yoga", .weekly, "2026-12-29 08:00"),
        ("Rent monthly", "Rent", .monthly, "2026-12-22"),
        ("Rent 1 jan every month", "Rent", .monthly, "2027-01-01"),
    ])
    func findsRepeats(_ text: String, _ title: String, _ rule: RepeatRule, _ due: String) throws {
        let result = parser.parse(text, now: now)
        let schedule = try #require(result.schedule)
        #expect(result.title == title)
        #expect(schedule.repeats == rule)
        #expect(describe(schedule.date, time: schedule.hasTime) == due)
    }

    @Test(arguments: [
        "Buy milk", "Buy sun cream", "Write weekly report", "Morning run", "Set up 24/7 support",
        "Add 1/2 cup sugar", "Review last Friday notes", "Read today's paper", "Friday", "Meet at 5 Main Street",
        "Buy 5 apples", "Plan 31 feb", "March for charity", "Fix in 3 places", "Every little helps", "",
    ])
    func leavesPlainTitlesAlone(_ text: String) {
        let result = parser.parse(text, now: now)
        #expect(result == ParsedTask(title: text))
    }

    @Test func slashedDatesFollowTheLocale() throws {
        let american = DateParser(calendar: testCalendar, locale: Locale(identifier: "en_US"))
        let schedule = try #require(american.parse("Party on 1/2", now: now).schedule)
        #expect(describe(schedule.date, time: false) == "2027-01-02")
    }

    @Test func nextWeekdayFromASunday() throws {
        let schedule = try #require(parser.parse("Call next monday", now: at("2026-12-27 10:00")).schedule)
        #expect(describe(schedule.date, time: false) == "2026-12-28")
    }
}

struct ScheduleTests {
    private func next(_ due: String, _ rule: RepeatRule, now: String, day: Int? = nil, hasTime: Bool = false) -> String? {
        Schedule(date: at(due), hasTime: hasTime, repeats: rule, repeatDay: day)
            .next(after: at(now), calendar: testCalendar).map { describe($0.date, time: false) }
    }

    @Test func repeatsMoveForward() {
        #expect(next("2026-12-22 12:00", .daily, now: "2026-12-22 10:00") == "2026-12-23")
        #expect(next("2026-12-25 12:00", .weekdays, now: "2026-12-25 10:00") == "2026-12-28")
        #expect(next("2026-12-26 12:00", .weekdays, now: "2026-12-26 10:00") == "2026-12-28")
        #expect(next("2026-12-22 12:00", .weekly, now: "2026-12-22 10:00") == "2026-12-29")
    }

    @Test func missedRepeatsAreSkipped() {
        #expect(next("2026-12-01 12:00", .daily, now: "2026-12-22 10:00") == "2026-12-22")
        #expect(next("2026-12-20 08:00", .daily, now: "2026-12-22 10:00", hasTime: true) == "2026-12-23")
    }

    @Test func monthEndReturnsToThe31st() {
        #expect(next("2027-01-31 12:00", .monthly, now: "2027-01-31 10:00", day: 31) == "2027-02-28")
        #expect(next("2027-02-28 12:00", .monthly, now: "2027-02-28 10:00", day: 31) == "2027-03-31")
    }

    @Test func dueTodayWithoutATimeIsNotLate() {
        let schedule = Schedule(date: at("2026-12-22 12:00"))
        #expect(TaskSection(schedule, now: at("2026-12-22 23:59"), calendar: testCalendar) == .today)
        #expect(TaskSection(schedule, now: at("2026-12-23 00:01"), calendar: testCalendar) == .overdue)
    }

    @Test func labels() {
        let text = DueText(calendar: testCalendar, locale: Locale(identifier: "en_US"))
        func short(_ due: String, time: Bool = true) -> String? {
            text.short(Schedule(date: at(due), hasTime: time), now: at("2026-12-22 10:00"))?.replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(short("2026-12-22 10:40") == "in 40 min")
        #expect(short("2026-12-22 17:00") == "5 PM")
        #expect(short("2026-12-22 17:30") == "5:30 PM")
        #expect(short("2026-12-22 09:15") == "45 min late")
        #expect(short("2026-12-21 12:00", time: false) == "1 day late")
        #expect(short("2026-12-22 12:00", time: false) == nil)
        #expect(short("2026-12-25 18:00") == "Fri 6 PM")
    }
}

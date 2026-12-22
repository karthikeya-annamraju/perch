import Foundation
import Testing
@testable import Perch

@MainActor
struct ReminderTests {
    private let plan = ReminderPlan(calendar: testCalendar, locale: Locale(identifier: "en_US"))
    private let now = at("2026-12-22 10:00")

    private func task(_ due: String, time: Bool = true, repeats: RepeatRule? = nil, snoozed: String? = nil, done: Bool = false) -> TaskSnapshot {
        TaskSnapshot(title: "T", completedAt: done ? now : nil, sortOrder: 1,
                     schedule: Schedule(date: at(due), hasTime: time, repeats: repeats), snoozedUntil: snoozed.map(at))
    }

    private func dates(_ tasks: TaskSnapshot...) -> [Date] { plan.reminders(for: tasks, now: now).map(\.date) }

    @Test func onlyUpcomingTimedOpenTasksGetOne() {
        #expect(dates(task("2026-12-22 18:00")) == [at("2026-12-22 18:00")])
        #expect(dates(task("2026-12-22 09:00")).isEmpty)
        #expect(dates(task("2026-12-23 12:00", time: false)).isEmpty)
        #expect(dates(task("2026-12-22 18:00", done: true)).isEmpty)
    }

    @Test func repeatsKeepRemindingAfterAMissedDay() {
        #expect(dates(task("2026-12-21 07:00", repeats: .daily)) ==
                [at("2026-12-23 07:00"), at("2026-12-24 07:00"), at("2026-12-25 07:00")])
    }

    @Test func snoozedTaskRemindsAtTheSnooze() {
        #expect(dates(task("2026-12-22 09:00", snoozed: "2026-12-22 11:00")) == [at("2026-12-22 11:00")])
        #expect(dates(task("2026-12-22 08:00", snoozed: "2026-12-22 09:30")).isEmpty)
    }

    @Test func soonestWinWhenThereAreTooMany() {
        let many = (0..<80).map { TaskSnapshot(title: "\($0)", sortOrder: $0, schedule: Schedule(date: now.addingTimeInterval(Double(80 - $0) * 60), hasTime: true)) }
        let result = plan.reminders(for: many, now: now)
        #expect(result.count == 60)
        #expect(result.first?.title == "79")
    }

    @Test func identifierLeadsBackToTheTask() throws {
        let item = task("2026-12-22 18:00")
        let reminder = try #require(plan.reminders(for: [item], now: now).first)
        #expect(Reminder.taskID(from: reminder.id) == item.id)
        #expect(Reminder.taskID(from: "nonsense") == nil)
    }

    // MARK: Buttons

    private func session() throws -> PanelSession {
        PanelSession(store: try makeStore(), calendar: testCalendar, settleTime: .zero, clock: { at("2026-12-22 18:05") })
    }

    @Test func doneFinishesOnceAndNeverReopens() throws {
        let s = try session()
        let id = try #require(s.store.add("Gym", schedule: Schedule(date: at("2026-12-22 18:00"), hasTime: true, repeats: .daily)))
        s.finish(id)
        s.finish(id)
        #expect(s.store.completed.map(\.id) == [id])
        #expect(s.store.open.map(\.dueDate) == [at("2026-12-23 18:00")])
    }

    @Test func snoozeKeepsTheDueDateAndMovingClearsIt() throws {
        let s = try session()
        let id = try #require(s.store.add("Call", schedule: Schedule(date: at("2026-12-22 18:00"), hasTime: true)))
        s.snooze(id)
        #expect(s.store.open.first?.snoozedUntil == at("2026-12-22 19:05"))
        #expect(s.store.open.first?.dueDate == at("2026-12-22 18:00"))
        s.postponeToTomorrow(id)
        #expect(s.store.open.first?.dueDate == at("2026-12-23 18:00"))
        #expect(s.store.open.first?.snoozedUntil == nil)
    }

    @Test func tomorrowDoesNotShiftAWeeklyTask() throws {
        let s = try session()
        let id = try #require(s.store.add("Bins", schedule: Schedule(date: at("2026-12-22 18:00"), hasTime: true, repeats: .weekly)))
        s.postponeToTomorrow(id)
        #expect(s.store.open.first?.snoozedUntil == at("2026-12-23 18:00"))
        s.finish(id)
        #expect(s.store.open.first?.dueDate == at("2026-12-29 18:00"))
    }

    @Test func menuBarFollowsTheDay() throws {
        let s = try session()
        #expect(s.menuBarState == .clear)
        s.store.add("Tomorrow", schedule: Schedule(date: at("2026-12-23 18:00"), hasTime: true))
        #expect(s.menuBarState == .clear)
        s.store.add("Tonight", schedule: Schedule(date: at("2026-12-22 21:00"), hasTime: true))
        #expect(s.menuBarState == .waiting(1))
        s.store.add("Missed", schedule: Schedule(date: at("2026-12-22 17:00"), hasTime: true))
        #expect(s.menuBarState == .late(2))
    }
}

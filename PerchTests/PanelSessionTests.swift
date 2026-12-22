import Foundation
import Testing
@testable import Perch

@MainActor
struct PanelSessionTests {
    private func session(_ titles: String...) throws -> PanelSession {
        let session = PanelSession(store: try makeStore(), calendar: testCalendar, locale: Locale(identifier: "en_IN"),
                                   settleTime: .zero, clock: { at("2026-12-22 10:00") })
        for title in titles { session.store.add(title) }
        return session
    }

    private func selectedTitle(_ s: PanelSession) -> String? {
        (s.store.open + s.store.completed).first { $0.id == s.selection }?.title
    }

    @Test func arrowsMoveAndStopAtTheEnds() throws {
        let s = try session("1", "2")
        _ = s.handle(.up)
        #expect(s.selection == nil)
        _ = s.handle(.down)
        #expect(selectedTitle(s) == "1")
        _ = s.handle(.down)
        _ = s.handle(.down)
        #expect(selectedTitle(s) == "2")
        _ = s.handle(.up)
        _ = s.handle(.up)
        #expect(s.selection == nil)
    }

    @Test func spaceCompletesAndMovesOn() throws {
        let s = try session("1", "2")
        _ = s.handle(.down)
        #expect(s.handle(.space))
        #expect(s.store.completed.map(\.title) == ["1"])
        #expect(selectedTitle(s) == "2")
        _ = s.handle(.space)
        #expect(s.selection == nil)
    }

    @Test func keysReachTheTextFieldWhenNothingIsSelected() throws {
        let s = try session("1")
        #expect(!s.handle(.space))
        #expect(!s.handle(.enter))
        #expect(!s.handle(.delete))
        #expect(!s.handle(.escape))
        #expect(s.store.open.count == 1)
    }

    @Test func typingClearsTheSelection() throws {
        let s = try session("1")
        _ = s.handle(.down)
        #expect(!s.handle(.other))
        #expect(s.selection == nil)
    }

    @Test func editSavesOnCommitAndEscapeDiscards() throws {
        let s = try session("Old")
        _ = s.handle(.down)
        _ = s.handle(.enter)
        s.editText = "Nope"
        #expect(s.handle(.escape))
        #expect(s.store.open.map(\.title) == ["Old"])

        _ = s.handle(.enter)
        s.editText = "New"
        #expect(!s.handle(.space)) // spaces are typed, not treated as "complete"
        s.panelWillClose()
        #expect(s.store.open.map(\.title) == ["New"])
        #expect(s.editing == nil)
    }

    @Test func undoLeavesTypedTextAlone() throws {
        let s = try session("1")
        s.input = "typing"
        #expect(!s.handle(.undo))
        s.input = ""
        #expect(s.handle(.undo))
        #expect(s.store.open.isEmpty)
        #expect(s.handle(.redo))
        #expect(s.store.open.count == 1)
    }

    private func add(_ s: PanelSession, _ text: String) {
        s.input = text
        s.submit()
    }

    @Test func groupsAndOrdersByDate() throws {
        let s = try session()
        for text in ["Someday", "Untimed today", "Later 14 jan", "Late today 5pm", "Early today 3pm", "Then tomorrow", "Soon friday"] { add(s, text) }
        s.store.add("Missed", schedule: Schedule(date: at("2026-12-20 12:00")))
        #expect(s.groups.map(\.section) == [.overdue, .today, .tomorrow, .week, .later, .undated])
        #expect(s.groups[1].tasks.map(\.title) == ["Early", "Late", "Untimed"])
        #expect(s.leftToday == 4)
        #expect(s.timedToday.count == 2)
    }

    @Test func dismissedDateStaysInTheTitle() throws {
        let s = try session()
        s.input = "Watch Black Friday"
        #expect(s.draft.schedule != nil)
        s.ignore(.date)
        s.submit()
        #expect(s.store.open.map(\.title) == ["Watch Black Friday"])
        #expect(s.store.open.first?.schedule == nil)

        // Editing something else in the title must not bring the date back.
        s.beginEdit(try #require(s.store.open.first?.id))
        s.editText = "Watch the Black Friday"
        s.commitEdit()
        #expect(s.store.open.first?.schedule == nil)

        s.input = "Next one friday"
        #expect(s.draft.schedule != nil)
    }

    @Test func editingKeepsTheHalfOfTheDateYouDidNotType() throws {
        let s = try session()
        add(s, "Call friday 6pm")
        let id = try #require(s.store.open.first?.id)
        func edit(_ text: String) { s.beginEdit(id); s.editText = text; s.commitEdit() }
        edit("Call 4pm")
        #expect(s.store.open.first?.dueDate == at("2026-12-25 16:00"))
        edit("Call tomorrow")
        #expect(s.store.open.first?.dueDate == at("2026-12-23 16:00"))
        edit("Ring")
        #expect(s.store.open.first?.dueDate == at("2026-12-23 16:00"))
        #expect(s.store.open.first?.title == "Ring")
    }

    @Test func reschedulingKeepsTheTime() throws {
        let s = try session()
        add(s, "Call tomorrow 6pm")
        let id = try #require(s.store.open.first?.id)
        s.reschedule(id, to: .nextWeek)
        #expect(s.store.open.first?.dueDate == at("2026-12-28 18:00"))
        s.select(id)
        #expect(s.handle(.today))
        #expect(s.store.open.first?.dueDate == at("2026-12-22 18:00"))
        s.reschedule(id, to: .none)
        #expect(s.store.open.first?.schedule == nil)
    }

    @Test func movingAPassedTimeToTodayDropsTheTime() throws {
        let s = try session()
        add(s, "Call tomorrow 8am")
        s.reschedule(try #require(s.store.open.first?.id), to: .today)
        #expect(s.groups.map(\.section) == [.today])
    }

    @Test func finishedTaskStaysPutThenSettles() async throws {
        let s = PanelSession(store: try makeStore(), calendar: testCalendar, settleTime: .milliseconds(50), clock: { at("2026-12-22 10:00") })
        let id = try #require(s.store.add("Gym", schedule: Schedule(date: at("2026-12-22 18:00"), hasTime: true, repeats: .daily)))
        let before = PanelLayout.height(for: s)
        s.toggle(id)
        #expect(s.groups.first?.tasks.map(\.id) == [id])
        #expect(s.finished.isEmpty)
        #expect(s.isDayDone)

        s.toggle(id) // changed your mind: the next repeat goes away too
        #expect(s.store.open.map(\.id) == [id])
        #expect(PanelLayout.height(for: s) == before)

        s.toggle(id)
        for _ in 0..<100 where s.finished.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(s.finished.map(\.id) == [id])
    }
}

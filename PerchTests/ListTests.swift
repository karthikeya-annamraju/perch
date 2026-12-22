import Foundation
import Testing
@testable import Perch

struct TaskParserTests {
    private let parser = TaskParser(dates: DateParser(calendar: testCalendar, locale: Locale(identifier: "en_IN")))
    private let now = at("2026-12-22 10:00")

    @Test func readsEverythingInAnyOrder() {
        for text in ["Pay rent tomorrow 6pm #home !high", "!high #home Pay rent tomorrow 6pm", "Pay rent #home tomorrow !h 6pm"] {
            let result = parser.parse(text, now: now)
            #expect(result.title == "Pay rent")
            #expect(result.listName == "home")
            #expect(result.priority == .high)
            #expect(result.schedule?.date == at("2026-12-23 18:00"))
        }
    }

    @Test(arguments: ["Learn C#", "Win #1 spot", "Say hello!", "#home", "Email a#b", "Wow !highly odd"])
    func leavesPlainTextAlone(_ text: String) {
        #expect(parser.parse(text, now: now) == ParsedTask(title: text))
    }

    @Test func otherScriptsWorkAsListNames() {
        #expect(parser.parse("పాలు కొను #ఇల్లు", now: now).listName == "ఇల్లు")
    }

    @Test func ignoredTokensStayInTheTitle() {
        let result = parser.parse("Post #swift tip friday", now: now, ignoring: [.list, .date])
        #expect(result == ParsedTask(title: "Post #swift tip friday"))
    }

    @Test func listNamesStayTypeable() {
        #expect(TaskParser.listName(from: " Side project ") == "Side-project")
        #expect(TaskParser.listName(from: "#home") == "home")
        #expect(TaskParser.listName(from: "  ") == nil)
        #expect(TaskParser.listName(from: "a!b") == nil)
    }
}

@MainActor
struct ListTests {
    private func session() throws -> PanelSession {
        PanelSession(store: try makeStore(), calendar: testCalendar, locale: Locale(identifier: "en_IN"),
                     settleTime: .zero, clock: { at("2026-12-22 10:00") })
    }

    @discardableResult
    private func add(_ s: PanelSession, _ text: String) -> UUID {
        s.input = text
        s.submit()
        return s.lastAdded!
    }

    private func titles(_ s: PanelSession) -> [String] { s.groups.flatMap(\.tasks).map(\.title) }

    @Test func typingAListMakesItOnceAndUndoRemovesBoth() throws {
        let s = try session()
        add(s, "A #Home")
        add(s, "B #home")
        #expect(s.store.lists.map(\.name) == ["Home"])
        s.undo()
        s.undo()
        #expect(s.store.lists.isEmpty && s.store.open.isEmpty)
        s.redo()
        #expect(s.store.list(s.store.open.first?.listID)?.name == "Home")
        #expect(s.store.saveError == nil)
    }

    @Test func filterShowsOneListAndAddsToIt() throws {
        let s = try session()
        add(s, "A today #home")
        add(s, "B today #work")
        s.show(list: s.store.list(named: "home")?.id)
        #expect(titles(s) == ["A"])
        #expect(s.leftToday == 1)
        #expect(s.menuBarState == .waiting(2))
        add(s, "C")
        #expect(titles(s) == ["A", "C"])
        add(s, "D #work")
        #expect(s.filter?.name == "work")
        #expect(titles(s) == ["B", "D"])
    }

    @Test func reminderRevealsAHiddenTask() throws {
        let s = try session()
        let id = add(s, "A #home")
        add(s, "B #work")
        s.show(list: s.store.list(named: "work")?.id)
        s.reveal(id)
        #expect(s.filter == nil)
        #expect(s.selection == id)
    }

    @Test func deletingAListKeepsTasksAndUndoes() throws {
        let s = try session()
        add(s, "A #home")
        let id = try #require(s.store.lists.first?.id)
        s.show(list: id)
        s.deleteList(id)
        #expect(titles(s) == ["A"])
        #expect(s.store.open.first?.listID == nil)
        s.undo()
        #expect(s.store.lists.map(\.id) == [id])
        #expect(s.store.open.first?.listID == id)
    }

    @Test func renamingRejectsDuplicates() throws {
        let s = try session()
        add(s, "A #home")
        add(s, "B #work")
        let id = try #require(s.store.list(named: "home")?.id)
        s.store.renameList(id, to: "WORK")
        #expect(s.store.list(id)?.name == "home")
        s.store.renameList(id, to: "Home")
        #expect(s.store.list(id)?.name == "Home")
    }

    @Test func tabCompletesAList() throws {
        let s = try session()
        add(s, "A #Work")
        s.input = "B #wo"
        #expect(s.handle(.tab))
        #expect(s.input == "B #Work ")
        s.submit()
        #expect(s.store.lists.count == 1)
        #expect(!s.handle(.tab))
    }

    @Test func priorityOrdersUntimedTasks() throws {
        let s = try session()
        for text in ["Low !low", "Plain", "High !high", "Medium !med"] { add(s, text) }
        #expect(titles(s) == ["High", "Medium", "Plain", "Low"])
    }

    @Test func editingCanChangeListAndPriority() throws {
        let s = try session()
        let id = add(s, "Call tomorrow 6pm")
        s.beginEdit(id)
        s.editText = "Call mum #home !high"
        s.commitEdit()
        let task = try #require(s.store.open.first)
        #expect(task.title == "Call mum")
        #expect(task.priority == .high)
        #expect(s.store.list(task.listID)?.name == "home")
        #expect(task.dueDate == at("2026-12-23 18:00"))
    }

    @Test func notesSaveHoweverTheDetailsClose() throws {
        let s = try session()
        let id = add(s, "A")
        s.toggleDetail(id)
        s.notesText = " one "
        s.panelWillClose()
        #expect(s.store.open.first?.notes == "one")
        s.toggleDetail(id)
        s.isWritingNotes = true
        s.notesText = "two"
        #expect(!s.handle(.space))
        #expect(s.handle(.escape))
        #expect(s.detail == nil)
        #expect(s.store.open.first?.notes == "two")
    }

    @Test func repeatsCarryListPriorityAndNotes() throws {
        let s = try session()
        let id = add(s, "Gym every day 7pm #health !high")
        s.store.setNotes(id, to: "Bring shoes")
        s.toggle(id)
        let next = try #require(s.store.open.first)
        #expect(next.id != id)
        #expect(next.priority == .high && next.notes == "Bring shoes" && next.listID == s.store.lists.first?.id)
    }

    @Test func listBarDoesNotTakeSpaceFromTheTasks() throws {
        let s = try session()
        add(s, "A")
        let before = PanelLayout.height(for: s) - PanelLayout.list(for: s)
        add(s, "B #home")
        #expect(PanelLayout.height(for: s) - PanelLayout.list(for: s) == before + PanelLayout.footer)
    }

    @Test func numberShortcutsSwitchLists() throws {
        let s = try session()
        add(s, "A #home")
        #expect(s.handle(.list(2)))
        #expect(s.filter?.name == "home")
        #expect(!s.handle(.list(3)))
        #expect(s.handle(.list(1)))
        #expect(s.filter == nil)
    }
}

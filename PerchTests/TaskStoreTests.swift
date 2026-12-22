import Foundation
import SwiftData
import Testing
@testable import Perch

@MainActor
func makeStore() throws -> TaskStore {
    try TaskStore(container: ModelContainer(for: TaskItem.self, ListItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
}

@MainActor
struct TaskStoreTests {
    @Test func tasksSurviveARestart() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PerchTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Test.store")
        do {
            let store = try TaskStore(container: TaskStore.container(at: url))
            store.add("Keep")
            let done = try #require(store.add("Done"))
            let gone = try #require(store.add("Gone"))
            store.toggleCompleted(done)
            store.delete(gone)
            store.undo()
            store.redo()
            #expect(store.saveError == nil)
        }
        let reopened = try TaskStore(container: TaskStore.container(at: url))
        #expect(reopened.open.map(\.title) == ["Keep"])
        #expect(reopened.completed.map(\.title) == ["Done"])
    }

    @Test func addTrimsAndIgnoresBlank() throws {
        let store = try makeStore()
        #expect(store.add("   ") == nil)
        store.add("  Milk \n")
        store.add("Eggs")
        #expect(store.open.map(\.title) == ["Milk", "Eggs"])
    }

    @Test func undoAndRedoEachKindOfChange() throws {
        let store = try makeStore()
        let id = try #require(store.add("A"))
        store.edit(id, title: "B", schedule: nil)
        store.toggleCompleted(id)
        store.delete(id)
        #expect(store.open.isEmpty && store.completed.isEmpty)

        store.undo()
        #expect(store.completed.map(\.title) == ["B"])
        store.undo()
        #expect(store.open.map(\.title) == ["B"])
        store.undo()
        #expect(store.open.map(\.title) == ["A"])
        store.undo()
        #expect(store.open.isEmpty)
        #expect(!store.canUndo)

        for _ in 0..<4 { store.redo() }
        #expect(store.open.isEmpty && store.completed.isEmpty)
        #expect(store.saveError == nil)
    }

    @Test func undoneDeleteReturnsToItsPlace() throws {
        let store = try makeStore()
        store.add("1")
        let middle = try #require(store.add("2"))
        store.add("3")
        store.delete(middle)
        store.undo()
        #expect(store.open.map(\.title) == ["1", "2", "3"])
    }

    @Test func blankOrUnchangedRenameDoesNothing() throws {
        let store = try makeStore()
        let id = try #require(store.add("A"))
        store.edit(id, title: "  ", schedule: nil)
        store.edit(id, title: "A", schedule: nil)
        store.undo()
        #expect(store.open.isEmpty)
    }

    /// Opens a real store written before due dates existed.
    @Test func olderTaskFilesStillOpen() throws {
        let source = try #require(Bundle(for: BundleMarker.self).url(forResource: "step2", withExtension: "store"))
        let folder = FileManager.default.temporaryDirectory.appending(path: "PerchTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Test.store")
        try FileManager.default.copyItem(at: source, to: url)

        let store = try TaskStore(container: TaskStore.container(at: url))
        #expect(store.open.map(\.title) == ["Old open task"])
        #expect(store.completed.map(\.title) == ["Old done task"])
        #expect(store.open.first?.schedule == nil)
        #expect(store.lists.isEmpty)
        store.add("New", schedule: Schedule(date: at("2026-12-25 18:00"), hasTime: true, repeats: .monthly, repeatDay: 25))
        #expect(store.saveError == nil)

        let reopened = try TaskStore(container: TaskStore.container(at: url))
        #expect(reopened.open.last?.schedule == Schedule(date: at("2026-12-25 18:00"), hasTime: true, repeats: .monthly, repeatDay: 25))
    }

    @Test func finishingARepeatAddsTheNextAndUndoesAsOne() throws {
        let store = try makeStore()
        let id = try #require(store.add("Gym", schedule: Schedule(date: at("2026-12-22 18:00"), hasTime: true, repeats: .daily)))
        store.toggleCompleted(id, now: at("2026-12-22 10:00"), calendar: testCalendar)
        #expect(store.completed.map(\.id) == [id])
        #expect(store.open.map(\.dueDate) == [at("2026-12-23 18:00")])

        store.undo()
        #expect(store.completed.isEmpty)
        #expect(store.open.map(\.id) == [id])
        #expect(store.open.first?.schedule?.repeats == .daily)
    }
}

private final class BundleMarker {}

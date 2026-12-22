import Foundation
import Observation
import SwiftData

/// The only place tasks are changed. Every change is saved straight away and can be undone.
@MainActor
@Observable
final class TaskStore {
    /// The first value is nil for something added, the second is nil for something deleted.
    private enum Change {
        case task(TaskSnapshot?, TaskSnapshot?)
        case list(ListSnapshot?, ListSnapshot?)

        var reversed: Change {
            switch self {
            case .task(let before, let after): .task(after, before)
            case .list(let before, let after): .list(after, before)
            }
        }
    }

    private static let undoLimit = 100

    private let context: ModelContext
    private var tasks: [TaskItem]
    private var allLists: [ListItem]
    /// Each step can hold several changes, such as finishing a repeating task and adding the next one.
    private var undoStack: [[Change]] = []
    private var redoStack: [[Change]] = []
    private(set) var saveError: String?
    @ObservationIgnored var didChange: (() -> Void)?

    init(container: ModelContainer) throws {
        context = ModelContext(container)
        context.autosaveEnabled = false
        tasks = try context.fetch(FetchDescriptor<TaskItem>())
        allLists = try context.fetch(FetchDescriptor<ListItem>())
    }

    static func container(at url: URL) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try ModelContainer(for: TaskItem.self, ListItem.self, configurations: ModelConfiguration(url: url))
    }

    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Perch/Perch.store")
    }

    // MARK: Reading

    var open: [TaskItem] {
        tasks.filter { !$0.isCompleted }.sorted { $0.sortOrder < $1.sortOrder }
    }

    /// Most recently completed first.
    var completed: [TaskItem] {
        tasks.filter(\.isCompleted).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    var lists: [ListItem] { allLists.sorted { $0.sortOrder < $1.sortOrder } }

    func list(_ id: UUID?) -> ListItem? { allLists.first { $0.id == id } }

    func list(named name: String) -> ListItem? {
        allLists.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    var canUndo: Bool { !undoStack.isEmpty }

    // MARK: Changing

    /// A `listName` that doesn't exist yet becomes a new list, and undo removes both together.
    @discardableResult
    func add(_ text: String, schedule: Schedule? = nil, listName: String? = nil, listID: UUID? = nil, priority: Priority = .none) -> UUID? {
        guard let title = Self.cleaned(text) else { return nil }
        let list = listName.map(findOrMakeList)
        let task = TaskSnapshot(title: title, sortOrder: nextSortOrder, schedule: schedule,
                                listID: list?.id ?? listID, priority: priority)
        perform([.task(nil, task)] + (list?.change.map { [$0] } ?? []))
        return task.id
    }

    /// Finishing a repeating task keeps it as history and adds the next one.
    func toggleCompleted(_ id: UUID, now: Date = .now, calendar: Calendar = .current) {
        guard let before = find(id)?.snapshot else { return }
        var after = before
        guard before.completedAt == nil else {
            after.completedAt = nil
            perform([.task(before, after)])
            return
        }
        after.completedAt = now
        after.snoozedUntil = nil
        var changes: [Change] = []
        if let next = before.schedule?.next(after: now, calendar: calendar) {
            after.schedule?.repeats = nil
            after.schedule?.repeatDay = nil
            changes.append(.task(nil, TaskSnapshot(title: before.title, sortOrder: before.sortOrder, schedule: next,
                                                   listID: before.listID, priority: before.priority, notes: before.notes)))
        }
        perform([.task(before, after)] + changes)
    }

    /// An empty title is ignored, so clearing the text can't wipe a task.
    func edit(_ id: UUID, title text: String, schedule: Schedule?, listName: String? = nil, priority: Priority? = nil) {
        guard let title = Self.cleaned(text) else { return }
        let list = listName.map(findOrMakeList)
        update(id, with: list?.change.map { [$0] } ?? []) {
            if let list { $0.listID = list.id }
            if let priority { $0.priority = priority }
            $0.title = title
            $0.schedule = schedule
        }
    }

    func reschedule(_ id: UUID, to schedule: Schedule?) {
        update(id) { $0.schedule = schedule }
    }

    func delete(_ id: UUID) {
        guard let task = find(id) else { return }
        perform([.task(task.snapshot, nil)])
    }

    func setPriority(_ id: UUID, to priority: Priority) { update(id) { $0.priority = priority } }

    func setNotes(_ id: UUID, to notes: String) { update(id) { $0.notes = notes } }

    func move(_ id: UUID, toList list: UUID?) { update(id) { $0.listID = list } }

    // MARK: Lists

    /// Ignored if the name is unusable or another list already has it.
    func renameList(_ id: UUID, to text: String) {
        guard let before = list(id)?.snapshot, let name = TaskParser.listName(from: text), name != before.name,
              list(named: name).map({ $0.id == id }) ?? true else { return }
        var after = before
        after.name = name
        perform([.list(before, after)])
    }

    func recolorList(_ id: UUID, to color: Int) {
        guard let before = list(id)?.snapshot, before.color != color else { return }
        var after = before
        after.color = color
        perform([.list(before, after)])
    }

    /// Keeps the tasks. They just stop belonging to a list.
    func deleteList(_ id: UUID) {
        guard let list = list(id)?.snapshot else { return }
        let moves = tasks.filter { $0.listID == id }.map { task in
            var after = task.snapshot
            after.listID = nil
            return Change.task(task.snapshot, after)
        }
        perform([.list(list, nil)] + moves)
    }

    private func findOrMakeList(_ name: String) -> (id: UUID, change: Change?) {
        if let list = list(named: name) { return (list.id, nil) }
        let used = Set(allLists.map(\.color))
        let color = (0..<Theme.listColors.count).first { !used.contains($0) } ?? allLists.count % Theme.listColors.count
        let list = ListSnapshot(name: name, color: color, sortOrder: (allLists.map(\.sortOrder).max() ?? 0) + 1)
        return (list.id, .list(nil, list))
    }

    func undo() {
        guard let changes = undoStack.popLast() else { return }
        redoStack.append(changes)
        for change in changes.reversed() { apply(change.reversed) }
        save()
    }

    func redo() {
        guard let changes = redoStack.popLast() else { return }
        undoStack.append(changes)
        for change in changes { apply(change) }
        save()
    }

    /// Whether the latest change was to this task, so un-ticking it straight away can simply undo.
    func lastChangeWas(to id: UUID) -> Bool {
        if case .task(_, let after?)? = undoStack.last?.first { after.id == id } else { false }
    }

    func snooze(_ id: UUID, until date: Date) {
        update(id) { $0.snoozedUntil = date }
    }

    // MARK: Internals

    private static func cleaned(_ text: String) -> String? {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private func find(_ id: UUID) -> TaskItem? { tasks.first { $0.id == id } }

    private func update(_ id: UUID, with extra: [Change] = [], _ edit: (inout TaskSnapshot) -> Void) {
        guard let before = find(id)?.snapshot else { return }
        var after = before
        edit(&after)
        if after.schedule != before.schedule { after.snoozedUntil = nil }
        if after != before { perform([.task(before, after)] + extra) }
    }

    private var nextSortOrder: Int { (tasks.map(\.sortOrder).max() ?? 0) + 1 }

    private func perform(_ changes: [Change]) {
        undoStack.append(changes)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        for change in changes { apply(change) }
        save()
    }

    private func apply(_ change: Change) {
        switch change {
        case .task(let old, let new): replace(old, with: new)
        case .list(let old, let new): replace(old, with: new)
        }
    }

    private func replace(_ old: ListSnapshot?, with new: ListSnapshot?) {
        if let new {
            if let list = list(new.id) {
                list.snapshot = new
            } else {
                let list = ListItem(new)
                context.insert(list)
                allLists.append(list)
            }
        } else if let old, let list = list(old.id) {
            allLists.removeAll { $0.id == old.id }
            context.delete(list)
        }
    }

    private func replace(_ old: TaskSnapshot?, with new: TaskSnapshot?) {
        if let new {
            if let task = find(new.id) {
                task.snapshot = new
            } else {
                let task = TaskItem(new)
                context.insert(task)
                tasks.append(task)
            }
        } else if let old, let task = find(old.id) {
            tasks.removeAll { $0.id == old.id }
            context.delete(task)
        }
    }

    private func save() {
        defer { didChange?() }
        do {
            try context.save()
            saveError = nil
        } catch {
            // Unsaved changes stay in the context, so the next change tries again.
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }
}

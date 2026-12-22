import Foundation
import Observation
import SwiftData

/// The only place tasks are changed. Every change is saved straight away and can be undone.
@MainActor
@Observable
final class TaskStore {
    /// `before` is nil for an added task, `after` is nil for a deleted one.
    private struct Change {
        let before: TaskSnapshot?
        let after: TaskSnapshot?
    }

    private static let undoLimit = 100

    private let context: ModelContext
    private var tasks: [TaskItem]
    /// Each step can hold several changes, such as finishing a repeating task and adding the next one.
    private var undoStack: [[Change]] = []
    private var redoStack: [[Change]] = []
    private(set) var saveError: String?
    @ObservationIgnored var didChange: (() -> Void)?

    init(container: ModelContainer) throws {
        context = ModelContext(container)
        context.autosaveEnabled = false
        tasks = try context.fetch(FetchDescriptor<TaskItem>())
    }

    static func container(at url: URL) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try ModelContainer(for: TaskItem.self, configurations: ModelConfiguration(url: url))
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

    var canUndo: Bool { !undoStack.isEmpty }

    // MARK: Changing

    @discardableResult
    func add(_ text: String, schedule: Schedule? = nil) -> UUID? {
        guard let title = Self.cleaned(text) else { return nil }
        let task = TaskSnapshot(title: title, sortOrder: nextSortOrder, schedule: schedule)
        perform([Change(before: nil, after: task)])
        return task.id
    }

    /// Finishing a repeating task keeps it as history and adds the next one.
    func toggleCompleted(_ id: UUID, now: Date = .now, calendar: Calendar = .current) {
        guard let before = find(id)?.snapshot else { return }
        var after = before
        guard before.completedAt == nil else {
            after.completedAt = nil
            perform([Change(before: before, after: after)])
            return
        }
        after.completedAt = now
        after.snoozedUntil = nil
        var changes: [Change] = []
        if let next = before.schedule?.next(after: now, calendar: calendar) {
            after.schedule?.repeats = nil
            after.schedule?.repeatDay = nil
            changes.append(Change(before: nil, after: TaskSnapshot(title: before.title, sortOrder: before.sortOrder, schedule: next)))
        }
        perform([Change(before: before, after: after)] + changes)
    }

    /// An empty title is ignored, so clearing the text can't wipe a task.
    func edit(_ id: UUID, title text: String, schedule: Schedule?) {
        guard let title = Self.cleaned(text) else { return }
        update(id) {
            $0.title = title
            $0.schedule = schedule
        }
    }

    func reschedule(_ id: UUID, to schedule: Schedule?) {
        update(id) { $0.schedule = schedule }
    }

    func delete(_ id: UUID) {
        guard let task = find(id) else { return }
        perform([Change(before: task.snapshot, after: nil)])
    }

    func undo() {
        guard let changes = undoStack.popLast() else { return }
        redoStack.append(changes)
        for change in changes.reversed() { replace(change.after, with: change.before) }
        save()
    }

    func redo() {
        guard let changes = redoStack.popLast() else { return }
        undoStack.append(changes)
        for change in changes { replace(change.before, with: change.after) }
        save()
    }

    /// Whether the latest change was to this task, so un-ticking it straight away can simply undo.
    func lastChangeWas(to id: UUID) -> Bool { undoStack.last?.first?.after?.id == id }

    func snooze(_ id: UUID, until date: Date) {
        update(id) { $0.snoozedUntil = date }
    }

    // MARK: Internals

    private static func cleaned(_ text: String) -> String? {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private func find(_ id: UUID) -> TaskItem? { tasks.first { $0.id == id } }

    private func update(_ id: UUID, _ edit: (inout TaskSnapshot) -> Void) {
        guard let before = find(id)?.snapshot else { return }
        var after = before
        edit(&after)
        if after.schedule != before.schedule { after.snoozedUntil = nil }
        if after != before { perform([Change(before: before, after: after)]) }
    }

    private var nextSortOrder: Int { (tasks.map(\.sortOrder).max() ?? 0) + 1 }

    private func perform(_ changes: [Change]) {
        undoStack.append(changes)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        for change in changes { replace(change.before, with: change.after) }
        save()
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

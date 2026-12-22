import Foundation
import SwiftData

@Model
final class TaskItem {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var completedAt: Date?
    var sortOrder: Int

    // Added after the first saved version, so each needs a default or to be optional.
    var dueDate: Date?
    var hasTime: Bool = false
    var repeatRule: String?
    var repeatDay: Int?
    var snoozedUntil: Date?

    init(_ snapshot: TaskSnapshot) {
        id = snapshot.id
        title = snapshot.title
        createdAt = snapshot.createdAt
        completedAt = snapshot.completedAt
        sortOrder = snapshot.sortOrder
        schedule = snapshot.schedule
        snoozedUntil = snapshot.snoozedUntil
    }

    var isCompleted: Bool { completedAt != nil }

    var schedule: Schedule? {
        get {
            dueDate.map { Schedule(date: $0, hasTime: hasTime, repeats: repeatRule.flatMap(RepeatRule.init), repeatDay: repeatDay) }
        }
        set {
            dueDate = newValue?.date
            hasTime = newValue?.hasTime ?? false
            repeatRule = newValue?.repeats?.rawValue
            repeatDay = newValue?.repeatDay
        }
    }

    var snapshot: TaskSnapshot {
        get {
            TaskSnapshot(id: id, title: title, createdAt: createdAt, completedAt: completedAt, sortOrder: sortOrder,
                         schedule: schedule, snoozedUntil: snoozedUntil)
        }
        set {
            title = newValue.title
            createdAt = newValue.createdAt
            completedAt = newValue.completedAt
            sortOrder = newValue.sortOrder
            schedule = newValue.schedule
            snoozedUntil = newValue.snoozedUntil
        }
    }
}

/// A plain copy of a task, so undo can restore one even after it has been deleted.
struct TaskSnapshot: Equatable {
    var id = UUID()
    var title: String
    var createdAt = Date.now
    var completedAt: Date?
    var sortOrder: Int
    var schedule: Schedule?
    /// Puts off the reminder only. The due date stays, so repeats keep their usual time.
    var snoozedUntil: Date?
}

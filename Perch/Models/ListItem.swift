import Foundation
import SwiftData

@Model
final class ListItem {
    @Attribute(.unique) var id: UUID
    var name: String
    /// Position in `Theme.listColors`.
    var color: Int
    var sortOrder: Int

    init(_ snapshot: ListSnapshot) {
        id = snapshot.id
        name = snapshot.name
        color = snapshot.color
        sortOrder = snapshot.sortOrder
    }

    var snapshot: ListSnapshot {
        get { ListSnapshot(id: id, name: name, color: color, sortOrder: sortOrder) }
        set {
            name = newValue.name
            color = newValue.color
            sortOrder = newValue.sortOrder
        }
    }
}

struct ListSnapshot: Equatable {
    var id = UUID()
    var name: String
    var color: Int
    var sortOrder: Int
}

enum Priority: Int, CaseIterable, Identifiable {
    case none = 0, low, medium, high

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: "Normal"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    var symbol: String? {
        switch self {
        case .none: nil
        case .low: "arrow.down"
        case .medium: "exclamationmark"
        case .high: "exclamationmark.2"
        }
    }

    /// Low sits below tasks with no priority.
    var rank: Int { self == .none ? 1 : self == .low ? 0 : rawValue }
}

import AppKit
import SwiftUI

enum Theme {
    /// Late-afternoon sun. Darker on light glass so it stays readable as text.
    static let accent = dynamic(light: NSColor(red: 0.72, green: 0.40, blue: 0.02, alpha: 1),
                                dark: NSColor(red: 1.00, green: 0.74, blue: 0.30, alpha: 1))
    /// For overdue tasks.
    static let late = dynamic(light: NSColor(red: 0.80, green: 0.17, blue: 0.16, alpha: 1),
                              dark: NSColor(red: 1.00, green: 0.45, blue: 0.40, alpha: 1))
    /// For delete buttons. Softer than `late`, so it doesn't look like a warning.
    static let delete = dynamic(light: NSColor(red: 0.80, green: 0.42, blue: 0.42, alpha: 1),
                                dark: NSColor(red: 0.93, green: 0.62, blue: 0.60, alpha: 1))
    static let tick = dynamic(light: .white, dark: NSColor(white: 0.1, alpha: 1))

    /// Kept clear of the accent and of red, which already mean something.
    static let listColors: [Color] = [
        dynamic(light: NSColor(red: 0.05, green: 0.50, blue: 0.50, alpha: 1), dark: NSColor(red: 0.35, green: 0.82, blue: 0.78, alpha: 1)),
        dynamic(light: NSColor(red: 0.18, green: 0.40, blue: 0.85, alpha: 1), dark: NSColor(red: 0.45, green: 0.67, blue: 1.00, alpha: 1)),
        dynamic(light: NSColor(red: 0.72, green: 0.22, blue: 0.55, alpha: 1), dark: NSColor(red: 0.98, green: 0.56, blue: 0.80, alpha: 1)),
        dynamic(light: NSColor(red: 0.25, green: 0.52, blue: 0.16, alpha: 1), dark: NSColor(red: 0.58, green: 0.85, blue: 0.45, alpha: 1)),
        dynamic(light: NSColor(red: 0.45, green: 0.30, blue: 0.80, alpha: 1), dark: NSColor(red: 0.72, green: 0.62, blue: 1.00, alpha: 1)),
        dynamic(light: NSColor(red: 0.42, green: 0.42, blue: 0.46, alpha: 1), dark: NSColor(red: 0.70, green: 0.70, blue: 0.75, alpha: 1)),
    ]

    static func listColor(_ index: Int) -> Color { listColors[abs(index) % listColors.count] }

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

/// One timing for everything that moves: quick to start, soft to stop.
@MainActor
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var duration: Double { isReduced ? 0.01 : 0.28 }

    static var move: Animation { .timingCurve(0.2, 0.9, 0.25, 1, duration: duration) }
    static var windowTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1) }
    static var pop: Animation { isReduced ? move : .spring(duration: 0.3, bounce: 0.35) }

    static func sweep(_ seconds: Double, delay: Double = 0) -> Animation {
        isReduced ? move : .timingCurve(0.3, 0.7, 0.2, 1, duration: seconds).delay(delay)
    }
}

/// Every height in the panel is fixed, so the window knows its final size before anything starts moving.
@MainActor
enum PanelLayout {
    static let width: CGFloat = 384
    static let corner: CGFloat = 24
    static let inset: CGFloat = 20
    static let rowInset: CGFloat = 10

    static let header: CGFloat = 76
    static let dayLine: CGFloat = 40
    static let quickAdd: CGFloat = 50
    static let chips: CGFloat = 30
    static let notice: CGFloat = 34
    static let footer: CGFloat = 42
    static let empty: CGFloat = 78
    static let bottom: CGFloat = 12

    static let row: CGFloat = 36
    static let sectionTitle: CGFloat = 30
    static let detailLine: CGFloat = 30
    static let notes: CGFloat = 62
    static let detailBottom: CGFloat = 10
    static let maxList: CGFloat = 460
    /// Long lists fade out at the bottom, to show there is more.
    static let fade: CGFloat = 20

    static func height(for session: PanelSession) -> CGFloat {
        header + dayLine + quickAdd + bottom + (session.store.lists.isEmpty ? 0 : footer)
            + (session.hasChips ? chips : 0)
            + (session.store.saveError == nil ? 0 : notice)
            + (session.reminderNotice == nil ? 0 : notice)
            + (session.groups.isEmpty ? empty : 0)
            + min(list(for: session), maxList)
    }

    static func list(for session: PanelSession) -> CGFloat {
        let open = session.groups.reduce(0) { $0 + sectionTitle + CGFloat($1.tasks.count) * row }
        let done = session.finished.isEmpty ? 0 : sectionTitle + (session.showsCompleted ? CGFloat(session.finished.count) * row : 0)
        return open + done + (session.detail == nil ? 0 : detail(for: session))
    }

    static func detail(for session: PanelSession) -> CGFloat {
        detailLine * (session.store.lists.isEmpty ? 2 : 3) + notes + detailBottom
    }
}

import SwiftUI

/// Today from 6 AM to midnight: how much has gone, and when timed tasks fall.
struct DayLine: View {
    let session: PanelSession

    private static let firstHour = 6.0

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let passed = session.isDayDone ? 1 : position(session.now)
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.12))
                    .frame(height: 2)
                Capsule()
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.accent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: session.isVisible ? max(width * passed, 2) : 0, height: 2)

                ForEach(session.timedToday) { task in
                    TaskDot(task: task, isLate: !task.isCompleted && (task.dueDate ?? .now) < session.now)
                        .position(x: width * position(task.dueDate ?? .now), y: 6)
                        .transition(.scale.combined(with: .opacity))
                }

                Circle().fill(Theme.accent)
                    .frame(width: 10, height: 10)
                    .shadow(color: Theme.accent.opacity(0.6), radius: 5)
                    .offset(x: (session.isVisible ? width * passed : 0) - 5)
                    .opacity(session.isDayDone ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .frame(height: 12)
            .animation(Motion.sweep(0.55, delay: 0.04), value: session.isVisible)
            .animation(Motion.sweep(0.6), value: session.isDayDone)
            .animation(Motion.pop, value: session.timedToday.map(\.id))

            ForEach([6, 12, 18], id: \.self) { hour in
                Text(label(hour))
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .offset(x: width * (Double(hour) - Self.firstHour) / (24 - Self.firstHour), y: 15)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today’s timeline, \(session.timedToday.count { !$0.isCompleted }) timed tasks left")
    }

    private func position(_ date: Date) -> Double {
        let parts = session.calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        return min(max((hour - Self.firstHour) / (24 - Self.firstHour), 0), 1)
    }

    private func label(_ hour: Int) -> String {
        session.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: session.now).map(DueText().time) ?? ""
    }
}

private struct TaskDot: View {
    let task: TaskItem
    let isLate: Bool

    var body: some View {
        Circle()
            .fill(task.isCompleted ? AnyShapeStyle(Theme.accent.opacity(0.5)) : AnyShapeStyle(isLate ? Theme.late : .primary))
            .frame(width: 6, height: 6)
            .scaleEffect(task.isCompleted ? 0.8 : 1)
            .animation(Motion.pop, value: task.isCompleted)
            .frame(width: 14, height: 14)
            .contentShape(.rect)
            .help("\(task.title), \(DueText().time(task.dueDate ?? .now))")
    }
}

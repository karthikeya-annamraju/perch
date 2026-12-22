import SwiftUI

struct TaskRow: View {
    let task: TaskItem
    /// Nil in the completed list.
    let section: TaskSection?
    @Bindable var session: PanelSession
    let highlight: Namespace.ID
    @State private var isHovering = false
    @FocusState private var isEditFocused: Bool

    private var isEditing: Bool { session.editing == task.id }
    private var isSelected: Bool { session.selection == task.id }
    private var isRescheduling: Bool { session.rescheduling == task.id }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Button { session.toggle(task.id) } label: {
                    TickCircle(isOn: task.isCompleted, isLate: section == .overdue)
                        .frame(width: 20, height: PanelLayout.row)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.isCompleted ? "Mark as not done" : "Mark as done")

                if isEditing { editor } else { title }
                trailing
            }
            .frame(height: PanelLayout.row)
            if isRescheduling { dateChoices.transition(.opacity.combined(with: .offset(y: -8))) }
        }
        .padding(.horizontal, PanelLayout.rowInset)
        .background { background }
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .id(task.id)
    }

    /// One highlight shared by all rows, so it glides from row to row instead of blinking.
    @ViewBuilder private var background: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: 9)
                .fill(.primary.opacity(0.09))
                .matchedGeometryEffect(id: "selection", in: highlight)
        } else if isHovering {
            RoundedRectangle(cornerRadius: 9).fill(.primary.opacity(0.04))
        }
    }

    private var title: some View {
        Text(task.title)
            .font(.system(size: 14))
            .foregroundStyle(task.isCompleted ? .secondary : .primary)
            .lineLimit(1)
            .overlay {
                Rectangle()
                    .fill(.secondary)
                    .frame(height: 1)
                    .scaleEffect(x: task.isCompleted ? 1 : 0, anchor: .leading)
            }
            .animation(Motion.sweep(0.3, delay: task.isCompleted ? 0.1 : 0), value: task.isCompleted)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
            .help(task.title)
            .onTapGesture(count: 2) { session.beginEdit(task.id) }
            .simultaneousGesture(TapGesture().onEnded { session.select(task.id) })
    }

    @ViewBuilder private var trailing: some View {
        if isEditing {
            if let schedule = session.editDraft?.schedule, schedule != task.schedule {
                Text(DueText().full(schedule, now: session.now))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .fixedSize()
            }
        } else if isHovering {
            HStack(spacing: 0) {
                if !task.isCompleted {
                    IconButton(symbol: "calendar", label: "Change date") { session.toggleRescheduling(task.id) }
                }
                IconButton(symbol: "pencil", label: "Edit") { session.beginEdit(task.id) }
                IconButton(symbol: "trash", label: "Delete") { session.delete(task.id) }
            }
            .transition(.opacity)
        } else if section != nil, let schedule = task.schedule {
            HStack(spacing: 4) {
                if let snooze = task.snoozedUntil, snooze > session.now {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 10, weight: .medium))
                        .help("Snoozed until \(DueText().time(snooze))")
                        .accessibilityLabel("Snoozed")
                }
                if let rule = schedule.repeats {
                    Image(systemName: "repeat")
                        .font(.system(size: 9, weight: .medium))
                        .accessibilityLabel("Repeats \(rule.label)")
                }
                if let due = DueText().short(schedule, now: session.now) {
                    Text(due).contentTransition(.numericText())
                }
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(section == .overdue ? AnyShapeStyle(Theme.late) : AnyShapeStyle(.secondary))
            .fixedSize()
            .transition(.opacity)
        }
    }

    private var dateChoices: some View {
        HStack(spacing: 6) {
            ForEach(PanelSession.DateChoice.allCases) { choice in
                Button(choice.rawValue) { session.reschedule(task.id, to: choice) }
                    .buttonStyle(ChoiceStyle())
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 31)
        .padding(.bottom, 10)
        .frame(height: PanelLayout.options)
    }

    private var editor: some View {
        TextField("Task", text: $session.editText)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .focused($isEditFocused)
            .onAppear { isEditFocused = true }
            .onSubmit { session.commitEdit() }
            .onChange(of: isEditFocused) { _, focused in
                if !focused && isEditing { session.commitEdit() }
            }
    }
}

/// Fills from the centre, then draws its tick.
struct TickCircle: View {
    let isOn: Bool
    let isLate: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(isLate ? AnyShapeStyle(Theme.late) : AnyShapeStyle(.secondary), lineWidth: 1.3)
                .opacity(isOn ? 0 : 1)
            Circle()
                .fill(Theme.accent)
                .scaleEffect(isOn ? 1 : 0.2)
                .opacity(isOn ? 1 : 0)
                .animation(Motion.pop, value: isOn)
            TickShape()
                .trim(from: 0, to: isOn ? 1 : 0)
                .stroke(Theme.tick, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                .animation(Motion.sweep(0.2, delay: isOn ? 0.1 : 0), value: isOn)
        }
        .frame(width: 17, height: 17)
    }
}

private struct TickShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.width * 0.28, y: rect.height * 0.52))
            path.addLine(to: CGPoint(x: rect.width * 0.44, y: rect.height * 0.68))
            path.addLine(to: CGPoint(x: rect.width * 0.73, y: rect.height * 0.35))
        }
    }
}

private struct ChoiceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 9)
            .frame(height: 23)
            .background(.primary.opacity(configuration.isPressed ? 0.18 : 0.08), in: .rect(cornerRadius: 7))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isHovering ? .primary : .secondary)
                .frame(width: 25, height: 25)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

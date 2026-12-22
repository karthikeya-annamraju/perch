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
    private var isShowingDetail: Bool { session.detail == task.id }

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

                if let symbol = task.priority.symbol, !isEditing {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(task.priority == .high && !task.isCompleted ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                        .padding(.trailing, -5)
                        .accessibilityLabel("\(task.priority.label) priority")
                        .transition(.scale.combined(with: .opacity))
                }
                if isEditing { editor } else { title }
                trailing
            }
            .frame(height: PanelLayout.row)
            if isShowingDetail { TaskDetail(task: task, session: session).transition(.opacity.combined(with: .offset(y: -8))) }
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
            .help(task.notes.isEmpty ? task.title : "\(task.title)\n\n\(task.notes)")
            .onTapGesture(count: 2) { session.beginEdit(task.id) }
            .simultaneousGesture(TapGesture().onEnded { session.select(task.id) })
    }

    @ViewBuilder private var trailing: some View {
        if isEditing {
            if let changes = editPreview {
                Text(changes)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .fixedSize()
            }
        } else if isHovering {
            HStack(spacing: 0) {
                if !task.isCompleted {
                    IconButton(symbol: isShowingDetail ? "chevron.up" : "chevron.down", label: "Date, list, priority and notes (→)") { session.toggleDetail(task.id) }
                }
                IconButton(symbol: "pencil", label: "Edit") { session.beginEdit(task.id) }
                IconButton(symbol: "trash", label: "Delete", color: Theme.delete) { session.delete(task.id) }
            }
            .transition(.opacity)
        } else if section != nil {
            HStack(spacing: 5) {
                if !task.notes.isEmpty {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Has notes")
                }
                if let snooze = task.snoozedUntil, snooze > session.now {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 10, weight: .medium))
                        .help("Snoozed until \(DueText().time(snooze))")
                        .accessibilityLabel("Snoozed")
                }
                if let rule = task.schedule?.repeats {
                    Image(systemName: "repeat")
                        .font(.system(size: 9, weight: .medium))
                        .accessibilityLabel("Repeats \(rule.label)")
                }
                if let due = task.schedule.flatMap({ DueText().short($0, now: session.now) }) {
                    Text(due).contentTransition(.numericText())
                }
                if session.filter == nil, let list = session.store.list(task.listID) {
                    Circle().fill(Theme.listColor(list.color))
                        .frame(width: 7, height: 7)
                        .padding(.leading, 2)
                        .help(list.name)
                        .accessibilityLabel("In \(list.name)")
                }
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(section == .overdue ? AnyShapeStyle(Theme.late) : AnyShapeStyle(.secondary))
            .fixedSize()
            .transition(.opacity)
        }
    }

    /// What saving the edit would change, besides the title.
    private var editPreview: String? {
        guard let draft = session.editDraft else { return nil }
        var parts: [String] = []
        if let schedule = draft.schedule, schedule != task.schedule { parts.append(DueText().full(schedule, now: session.now)) }
        if let name = draft.listName { parts.append("#\(session.store.list(named: name)?.name ?? name)") }
        if let priority = draft.priority { parts.append(priority.label) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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

struct IconButton: View {
    let symbol: String
    let label: String
    var color: Color?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(color.map { AnyShapeStyle($0.opacity(isHovering ? 1 : 0.8)) } ?? AnyShapeStyle(isHovering ? .primary : .secondary))
                .frame(width: 25, height: 25)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

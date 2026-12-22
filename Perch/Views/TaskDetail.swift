import SwiftUI

/// Unfolds under a task: date, priority, list and notes.
struct TaskDetail: View {
    let task: TaskItem
    @Bindable var session: PanelSession
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line {
                ForEach(PanelSession.DateChoice.allCases) { choice in
                    Button(choice.rawValue) { session.reschedule(task.id, to: choice) }
                        .buttonStyle(ChoiceStyle())
                }
            }
            line {
                ForEach(Priority.allCases) { priority in
                    Button { session.store.setPriority(task.id, to: priority) } label: {
                        HStack(spacing: 4) {
                            if let symbol = priority.symbol { Image(systemName: symbol).font(.system(size: 8, weight: .bold)) }
                            Text(priority.label)
                        }
                    }
                    .buttonStyle(ChoiceStyle(isOn: task.priority == priority))
                }
            }
            if !session.store.lists.isEmpty {
                ScrollView(.horizontal) {
                    line {
                        Button("No list") { session.store.move(task.id, toList: nil) }
                            .buttonStyle(ChoiceStyle(isOn: session.store.list(task.listID) == nil))
                        ForEach(session.store.lists) { list in
                            Button(list.name) { session.store.move(task.id, toList: list.id) }
                                .buttonStyle(ChoiceStyle(isOn: task.listID == list.id, dot: Theme.listColor(list.color)))
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: PanelLayout.detailLine)
            }
            notes
        }
        .padding(.leading, 31)
        .padding(.bottom, PanelLayout.detailBottom)
        .frame(height: PanelLayout.detail(for: session), alignment: .top)
        .animation(Motion.move, value: task.priority)
        .animation(Motion.move, value: task.listID)
    }

    private func line(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 6, content: content)
            .frame(height: PanelLayout.detailLine, alignment: .leading)
    }

    private var notes: some View {
        TextEditor(text: $session.notesText)
            .font(.system(size: 12))
            .scrollContentBackground(.hidden)
            .focused($isWriting)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .background(alignment: .topLeading) {
                if session.notesText.isEmpty {
                    Text("Notes")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 9)
                }
            }
            .background(.primary.opacity(isWriting ? 0.08 : 0.05), in: .rect(cornerRadius: 8))
            .padding(.top, 4)
            .frame(height: PanelLayout.notes)
            .onChange(of: isWriting) { _, writing in
                session.isWritingNotes = writing
                if !writing { session.commitNotes() }
            }
    }
}

struct ChoiceStyle: ButtonStyle {
    var isOn = false
    var dot: Color?

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            if let dot { Circle().fill(dot).frame(width: 6, height: 6) }
            configuration.label.lineLimit(1)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        .padding(.horizontal, 9)
        .frame(height: 23)
        .background(.primary.opacity(configuration.isPressed ? 0.2 : isOn ? 0.15 : 0.06), in: .rect(cornerRadius: 7))
        .contentShape(.rect)
        .scaleEffect(configuration.isPressed ? 0.96 : 1)
        .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

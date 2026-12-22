import SwiftUI

struct TaskListView: View {
    let session: PanelSession
    @Namespace private var highlight

    private var overflows: Bool { PanelLayout.list(for: session) > PanelLayout.maxList }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(session.groups) { group in
                        sectionTitle(group)
                        ForEach(group.tasks) { row($0, in: group.section) }
                    }
                    if !session.finished.isEmpty {
                        finishedTitle
                        if session.showsCompleted {
                            ForEach(session.finished) { row($0, in: nil) }
                        }
                    }
                }
                .padding(.bottom, overflows ? PanelLayout.fade : 0)
                .animation(Motion.move, value: arrangement)
                .animation(Motion.move, value: session.selection)
            }
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, overflows ? .clear : .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: PanelLayout.fade)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: session.selection) { _, id in
                if let id { withAnimation(Motion.move) { proxy.scrollTo(id) } }
            }
            .onChange(of: session.lastAdded) { _, id in
                if let id { withAnimation(Motion.move) { proxy.scrollTo(id) } }
            }
        }
        .padding(.horizontal, PanelLayout.inset - PanelLayout.rowInset)
        .padding(.bottom, PanelLayout.bottom)
    }

    /// Changes whenever rows appear, leave or move, which is what should animate.
    private var arrangement: [String] {
        session.groups.flatMap { group in ["\(group.id)"] + group.tasks.map(\.id.uuidString) }
            + ["done"] + (session.showsCompleted ? session.finished.map(\.id.uuidString) : [])
            + ["\(session.finished.isEmpty)", session.rescheduling?.uuidString ?? ""]
    }

    private func row(_ task: TaskItem, in section: TaskSection?) -> some View {
        TaskRow(task: task, section: section, session: session, highlight: highlight)
            .transition(.opacity.combined(with: .offset(y: -8)))
    }

    private func sectionTitle(_ group: TaskGroup) -> some View {
        Text(group.section.title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(group.section == .overdue ? AnyShapeStyle(Theme.late) : AnyShapeStyle(.secondary))
            .padding(.horizontal, PanelLayout.rowInset)
            .padding(.bottom, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: PanelLayout.sectionTitle, alignment: .bottomLeading)
            .transition(.opacity)
            .accessibilityAddTraits(.isHeader)
    }

    private var finishedTitle: some View {
        Button { session.toggleShowsCompleted() } label: {
            HStack(spacing: 5) {
                Text("\(session.finished.count) completed")
                    .contentTransition(.numericText(value: Double(session.finished.count)))
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(session.showsCompleted ? 90 : 0))
                Spacer()
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, PanelLayout.rowInset)
            .frame(height: PanelLayout.sectionTitle)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .transition(.opacity)
    }
}

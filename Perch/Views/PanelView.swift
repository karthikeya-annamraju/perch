import KeyboardShortcuts
import SwiftUI

struct PanelView: View {
    @Bindable var session: PanelSession
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .entrance(0, isVisible: session.isVisible)
            DayLine(session: session)
                .padding(.horizontal, PanelLayout.inset)
                .frame(height: PanelLayout.dayLine, alignment: .top)
            quickAdd
                .entrance(1, isVisible: session.isVisible)
            if session.hasChips {
                chips.transition(.opacity.combined(with: .offset(y: -6)))
            }
            if let error = session.store.saveError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.late)
                    .lineLimit(2)
                    .padding(.horizontal, PanelLayout.inset)
                    .frame(height: PanelLayout.notice)
            }
            if let notice = session.reminderNotice {
                Button { Reminders.openSettings() } label: {
                    Label(notice, systemImage: "bell.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, PanelLayout.inset)
                .frame(height: PanelLayout.notice)
                .help(notice)
                .transition(.opacity)
            }
            Group {
                if session.groups.isEmpty { emptyState.transition(.opacity) }
                TaskListView(session: session)
            }
            .entrance(2, isVisible: session.isVisible)
            if !session.store.lists.isEmpty { ListBar(session: session) }
        }
        .animation(Motion.move, value: session.hasChips)
        .frame(width: PanelLayout.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipShape(.rect(cornerRadius: PanelLayout.corner))
        .glassEffect(.regular, in: .rect(cornerRadius: PanelLayout.corner))
        .tint(Theme.accent)
        .ignoresSafeArea()
        .onChange(of: session.openCount, initial: true) { isInputFocused = true }
        .onChange(of: session.editing) { _, editing in
            if editing == nil { isInputFocused = true }
        }
        .onChange(of: session.detail) { _, detail in
            if detail == nil, session.editing == nil { isInputFocused = true }
        }
        .onChange(of: session.editingList) { _, editing in
            if editing == nil { isInputFocused = true }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(session.now, format: .dateTime.weekday(.wide))
                    .font(.system(size: 23, weight: .semibold))
                    .fontWidth(.expanded)
                Text(session.now, format: .dateTime.day().month(.wide))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if session.store.canUndo {
                IconButton(symbol: "arrow.uturn.backward", label: "Undo (⌘Z)") { session.undo() }
                    .transition(.opacity)
            }
            summary
        }
        .padding(.horizontal, PanelLayout.inset)
        .padding(.top, 18)
        .frame(height: PanelLayout.header, alignment: .top)
        .animation(Motion.move, value: session.store.canUndo)
        .animation(Motion.move, value: session.leftToday)
    }

    private var summary: some View {
        Group {
            if session.leftToday > 0 {
                Text("\(session.leftToday) left")
                    .contentTransition(.numericText(value: Double(session.leftToday)))
            } else {
                Text(session.isDayDone ? "Day done" : "Free day")
                    .foregroundStyle(session.isDayDone ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
            }
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
    }

    // MARK: Adding

    private var quickAdd: some View {
        HStack(spacing: 10) {
            TextField(session.filter.map { "Add to \($0.name)…" } ?? "What needs doing?", text: $session.input)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($isInputFocused)
                .onSubmit {
                    session.submit()
                    isInputFocused = true
                }
            if session.input.isEmpty, let shortcut = KeyboardShortcuts.getShortcut(for: .togglePanel) {
                Text(shortcut.description)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .transition(.opacity)
            }
        }
        .animation(Motion.move, value: session.input.isEmpty)
        .frame(height: 40)
        .overlay(alignment: .bottom) { inkLine }
        .padding(.horizontal, PanelLayout.inset)
        .frame(height: PanelLayout.quickAdd, alignment: .top)
    }

    /// What was understood from the typed text.
    private var chips: some View {
        let draft = session.draft
        let pop = AnyTransition.scale(scale: 0.7, anchor: .leading).combined(with: .opacity)
        return HStack(spacing: 6) {
            if let schedule = draft.schedule {
                TokenChip(text: DueText().full(schedule, now: session.now), symbol: schedule.repeats == nil ? nil : "repeat",
                          help: (schedule.repeats.map { "Repeats \($0.label). " } ?? "") + "Click if this isn’t a date") { session.ignore(.date) }
                    .transition(pop)
            }
            if let suggestion = session.suggestedList {
                TokenChip(text: "\(suggestion.name)  ⇥", dot: Theme.listColor(suggestion.color), color: Theme.listColor(suggestion.color),
                          help: "Press Tab to use this list") { session.acceptSuggestion() }
                    .transition(pop)
            } else if let name = draft.listName {
                let list = session.store.list(named: name)
                let color = list.map { Theme.listColor($0.color) } ?? .secondary
                TokenChip(text: list?.name ?? "New list: \(name)", dot: color, color: color, help: "Click if this isn’t a list") { session.ignore(.list) }
                    .transition(pop)
            }
            if let priority = draft.priority {
                TokenChip(text: priority.label, symbol: priority.symbol, color: priority == .high ? Theme.accent : .secondary,
                          help: "Click if this isn’t a priority") { session.ignore(.priority) }
                    .transition(pop)
            }
            Spacer(minLength: 0)
        }
        .animation(Motion.pop, value: draft)
        .padding(.horizontal, PanelLayout.inset)
        .frame(height: PanelLayout.chips, alignment: .top)
    }

    /// A hairline that fills with colour once you start typing.
    private var inkLine: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.primary.opacity(0.12)).frame(height: 1)
            Rectangle().fill(Theme.accent).frame(height: 1.5)
                .scaleEffect(x: session.input.isEmpty ? 0 : 1, anchor: .leading)
        }
        .animation(Motion.sweep(0.35), value: session.input.isEmpty)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(session.isDayDone ? "That’s everything." : session.filter.map { "Nothing in \($0.name)." } ?? "Nothing on your list.")
                .font(.system(size: 14, weight: .medium))
            Text("Try “Pay rent tomorrow 6pm #home !high”")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, PanelLayout.inset)
        .padding(.top, 14)
        .frame(height: PanelLayout.empty, alignment: .top)
    }
}

/// One thing recognised in the typed text. Click it to treat those words as plain text.
struct TokenChip: View {
    let text: String
    var symbol: String?
    var dot: Color?
    var color = Theme.accent
    let help: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 6, height: 6) }
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .semibold)) }
                Text(text).contentTransition(.numericText()).lineLimit(1)
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .frame(height: 23)
            .background(color.opacity(isHovering ? 0.24 : 0.14), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
    }
}

private extension View {
    /// Parts of the panel settle into place one just after another when it opens.
    func entrance(_ order: Int, isVisible: Bool) -> some View {
        opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || Motion.isReduced ? 0 : -6)
            .animation(Motion.sweep(0.3, delay: Double(order) * 0.035), value: isVisible)
    }
}

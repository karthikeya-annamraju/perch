import Foundation
import Observation

/// Keys the panel acts on itself. Everything else goes to the text field.
enum PanelKey: Equatable {
    case up, down, left, right, space, enter, delete, escape, tab, undo, redo, today, other
    /// 1 shows everything, 2 onwards are the lists in order.
    case list(Int)
}

struct TaskGroup: Identifiable {
    let section: TaskSection
    let tasks: [TaskItem]
    var id: Int { section.rawValue }
}

/// What the panel is showing: typed text, the selected row and any edit in progress.
@MainActor
@Observable
final class PanelSession {
    let store: TaskStore
    let calendar: Calendar
    private let parser: TaskParser
    private let clock: () -> Date
    /// How long a finished task stays in place so its tick can be seen.
    private let settleTime: Duration

    var input = "" {
        didSet { if input != oldValue { readInput() } }
    }
    private(set) var draft = ParsedTask(title: "")
    private var ignoring: Set<TaskParser.Token> = []

    var editText = ""
    var showsCompleted = false
    /// Set when tasks need reminders but macOS won't show them.
    var reminderNotice: String?
    private(set) var selection: UUID?
    private(set) var editing: UUID?
    /// The task whose details are unfolded.
    private(set) var detail: UUID?
    var notesText = ""
    var isWritingNotes = false
    private(set) var editingList: UUID?
    var listNameText = ""
    private var filterID: UUID?
    private(set) var lastAdded: UUID?
    private(set) var settling: Set<UUID> = []
    @ObservationIgnored private var settleTimers: [UUID: Task<Void, Never>] = [:]
    private(set) var now: Date
    private(set) var isVisible = false
    /// Goes up each time the panel opens, so the view can refocus.
    private(set) var openCount = 0

    init(store: TaskStore, calendar: Calendar = .current, locale: Locale = .current,
         settleTime: Duration = .milliseconds(650), clock: @escaping () -> Date = { .now }) {
        self.store = store
        self.calendar = calendar
        self.settleTime = settleTime
        self.clock = clock
        parser = TaskParser(dates: DateParser(calendar: calendar, locale: locale))
        now = clock()
    }

    // MARK: What to show

    var groups: [TaskGroup] {
        let tasks = (store.open + store.completed.filter { settling.contains($0.id) }).filter(isInFilter)
        let bySection = Dictionary(grouping: tasks) { TaskSection($0.schedule, now: now, calendar: calendar) }
        return TaskSection.allCases.compactMap { section in
            bySection[section].map { TaskGroup(section: section, tasks: $0.sorted(by: Self.comesFirst)) }
        }
    }

    var finished: [TaskItem] { store.completed.filter { !settling.contains($0.id) && isInFilter($0) } }

    /// The list being shown, or nil for everything.
    var filter: ListItem? { store.list(filterID) }

    private func isInFilter(_ task: TaskItem) -> Bool { filter.map { $0.id == task.listID } ?? true }

    /// Overdue tasks count too: they still need doing today.
    var leftToday: Int { store.open.count { isInFilter($0) && needsDoingToday($0) } }

    private func needsDoingToday(_ task: TaskItem) -> Bool {
        [.overdue, .today].contains(TaskSection(task.schedule, now: now, calendar: calendar))
    }

    var isDayDone: Bool {
        leftToday == 0 && store.completed.contains { task in
            guard let done = task.completedAt, task.schedule != nil, isInFilter(task) else { return false }
            return calendar.isDate(done, inSameDayAs: now)
        }
    }

    enum MenuBarState: Equatable {
        case clear, waiting(Int), late(Int)
    }

    var menuBarState: MenuBarState {
        let left = store.open.count(where: needsDoingToday) // the icon ignores the list being shown
        guard left > 0 else { return .clear }
        let isLate = store.open.contains { $0.schedule?.isOverdue(at: now, calendar: calendar) == true }
        return isLate ? .late(left) : .waiting(left)
    }

    /// Tasks with a time today, for the day line.
    var timedToday: [TaskItem] {
        (store.open + store.completed).filter { task in
            isInFilter(task) && task.hasTime && task.dueDate.map { calendar.isDate($0, inSameDayAs: now) } == true
        }
    }

    /// Timed tasks in order, then the rest of that day by priority, then by when they were added.
    private static func comesFirst(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if let x = a.dueDate, let y = b.dueDate {
            if a.hasTime != b.hasTime, Calendar.current.isDate(x, inSameDayAs: y) { return a.hasTime }
            if x != y { return x < y }
        }
        return (-a.priority.rank, a.sortOrder, a.createdAt) < (-b.priority.rank, b.sortOrder, b.createdAt)
    }

    // MARK: Opening and closing

    func panelDidOpen() {
        now = clock()
        readInput()
        selection = nil
        openCount += 1
    }

    func panelDidAppear() { isVisible = true }

    func panelWillClose() {
        commitEdit()
        commitListEdit()
        closeDetail()
    }

    func panelDidClose() {
        isVisible = false
        settling = []
    }

    /// Keeps "in 20 min" honest while the panel stays open.
    func tick() {
        now = clock()
        readInput()
    }

    // MARK: Adding

    private func readInput() {
        if input.isEmpty { ignoring = [] }
        draft = parser.parse(input, now: now, ignoring: ignoring)
    }

    /// For when a word like "Friday" was part of the title.
    func ignore(_ token: TaskParser.Token) {
        ignoring.insert(token)
        readInput()
    }

    var hasChips: Bool { draft.schedule != nil || draft.listName != nil || draft.priority != nil }

    /// An existing list that a half-typed `#wor` could mean. Tab accepts it.
    var suggestedList: ListItem? {
        guard !ignoring.contains(.list), let partial = TaskParser.unfinishedList(in: input), store.list(named: partial) == nil else { return nil }
        return store.lists.first { $0.name.lowercased().hasPrefix(partial.lowercased()) }
    }

    func acceptSuggestion() {
        guard let list = suggestedList, let partial = TaskParser.unfinishedList(in: input) else { return }
        input = String(input.dropLast(partial.count)) + list.name + " "
    }

    func submit() {
        guard let id = store.add(draft.title, schedule: draft.schedule, listName: draft.listName, listID: filter?.id,
                                 priority: draft.priority ?? .none) else { return }
        // Never let a new task vanish into a list that isn't showing.
        if filter != nil, let list = store.open.first(where: { $0.id == id })?.listID { filterID = list }
        lastAdded = id
        input = ""
        selection = nil
    }

    // MARK: Acting on a task

    func select(_ id: UUID) {
        if editing != id { commitEdit() }
        if detail != id { closeDetail() }
        selection = id
    }

    func toggle(_ id: UUID) {
        commitEdit()
        closeDetail()
        now = clock()
        if settling.remove(id) != nil {
            settleTimers.removeValue(forKey: id)?.cancel()
            // Un-ticked straight away. Undo also takes back the next repeat, if one was added.
            store.lastChangeWas(to: id) ? store.undo() : store.toggleCompleted(id, now: now, calendar: calendar)
            return
        }
        moveSelectionOff(id)
        let isFinishing = store.open.contains { $0.id == id }
        if isFinishing, settleTime > .zero { settling.insert(id) }
        store.toggleCompleted(id, now: now, calendar: calendar)
        guard isFinishing, settleTime > .zero else { return }
        settleTimers[id] = Task { [weak self, settleTime] in
            try? await Task.sleep(for: settleTime)
            guard !Task.isCancelled else { return }
            self?.settling.remove(id)
            self?.settleTimers[id] = nil
        }
    }

    func delete(_ id: UUID) {
        if editing == id { cancelEdit() }
        closeDetail()
        moveSelectionOff(id)
        store.delete(id)
    }

    func undo() {
        cancelEdit()
        closeDetail()
        settling = []
        store.undo()
        dropStaleSelection()
    }

    func redo() {
        cancelEdit()
        closeDetail()
        store.redo()
        dropStaleSelection()
    }

    func toggleShowsCompleted() {
        commitEdit()
        showsCompleted.toggle()
        dropStaleSelection()
    }

    // MARK: From a reminder

    /// Unlike `toggle`, never re-opens a task that is already done.
    func finish(_ id: UUID) {
        guard isOpen(id) else { return }
        if isVisible {
            toggle(id)
        } else {
            now = clock()
            store.toggleCompleted(id, now: now, calendar: calendar)
        }
    }

    func snooze(_ id: UUID) {
        guard isOpen(id) else { return }
        now = clock()
        store.snooze(id, until: now.addingTimeInterval(60 * 60))
    }

    func postponeToTomorrow(_ id: UUID) {
        guard let schedule = store.open.first(where: { $0.id == id })?.schedule else { return }
        now = clock()
        guard let day = calendar.date(byAdding: .day, value: 1, to: now) else { return }
        let moved = schedule.moved(to: day, calendar: calendar)
        if schedule.repeats == nil {
            store.reschedule(id, to: moved)
        } else {
            // Moving it would shift every later repeat, so only the reminder waits.
            store.snooze(id, until: moved.date)
        }
    }

    private func isOpen(_ id: UUID) -> Bool { store.open.contains { $0.id == id } }

    // MARK: Changing the date

    enum DateChoice: String, CaseIterable, Identifiable {
        case today = "Today", tomorrow = "Tomorrow", nextWeek = "Next week", none = "No date"
        var id: Self { self }
    }

    func toggleDetail(_ id: UUID) {
        let isClosing = detail == id
        commitEdit()
        closeDetail()
        guard let task = store.open.first(where: { $0.id == id }) else { return }
        selection = id
        guard !isClosing else { return }
        notesText = task.notes
        detail = id
    }

    /// Notes are saved on the way out, however the details are closed.
    func closeDetail() {
        guard detail != nil else { return }
        commitNotes()
        isWritingNotes = false
        detail = nil
    }

    func commitNotes() {
        guard let id = detail else { return }
        store.setNotes(id, to: notesText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func reschedule(_ id: UUID, to choice: DateChoice) {
        closeDetail()
        guard let task = store.open.first(where: { $0.id == id }) else { return }
        now = clock()
        let day: Date? = switch choice {
        case .today: now
        case .tomorrow: calendar.date(byAdding: .day, value: 1, to: now)
        case .nextWeek: parser.parse("x next week", now: now).schedule?.date
        case .none: nil
        }
        store.reschedule(id, to: day.map { day in
            var moved = (task.schedule ?? .day(day, calendar: calendar)).moved(to: day, calendar: calendar)
            // Moving a 9 AM task to today in the afternoon shouldn't make it late on arrival.
            if choice == .today, moved.isOverdue(at: now, calendar: calendar) {
                moved.hasTime = false
                moved.date = calendar.noon(on: day)
            }
            return moved
        })
    }

    // MARK: Lists

    func show(list id: UUID?) {
        commitEdit()
        commitListEdit()
        closeDetail()
        filterID = id
        dropStaleSelection()
    }

    /// Selects a task even if the list being shown would hide it.
    func reveal(_ id: UUID) {
        if !visible.contains(where: { $0.id == id }) { show(list: nil) }
        select(id)
    }

    func beginListEdit(_ id: UUID) {
        commitEdit()
        closeDetail()
        guard let list = store.list(id) else { return }
        listNameText = list.name
        editingList = id
    }

    func commitListEdit() {
        guard let id = editingList else { return }
        editingList = nil
        store.renameList(id, to: listNameText)
    }

    func deleteList(_ id: UUID) {
        editingList = nil
        filterID = nil
        store.deleteList(id)
    }

    // MARK: Editing in place

    func beginEdit(_ id: UUID) {
        commitEdit()
        closeDetail()
        guard let task = visible.first(where: { $0.id == id }) else { return }
        editText = task.title
        selection = id
        editing = id
    }

    /// The task as it will be saved. Typing a new date moves it; a date already in the title is left as text.
    var editDraft: ParsedTask? {
        guard let id = editing, let task = visible.first(where: { $0.id == id }) else { return nil }
        let original = parser.parse(task.title, now: now)
        var literal: Set<TaskParser.Token> = []
        if original.schedule != nil { literal.insert(.date) }
        if original.listName != nil { literal.insert(.list) }
        if original.priority != nil { literal.insert(.priority) }

        var parsed = parser.parse(editText, now: now, ignoring: literal)
        guard var schedule = parsed.schedule else {
            parsed.schedule = task.schedule
            return parsed
        }
        if let current = task.schedule {
            if !parsed.namesDay, schedule.repeats == nil {
                schedule = schedule.moved(to: current.date, calendar: calendar)
            } else if !schedule.hasTime, current.hasTime {
                schedule = Schedule(date: current.date, hasTime: true, repeats: schedule.repeats).moved(to: schedule.date, calendar: calendar)
            }
            if schedule.repeats == nil, let rule = current.repeats {
                schedule.repeats = rule
                schedule.repeatDay = rule == .monthly ? calendar.component(.day, from: schedule.date) : nil
            }
        }
        parsed.schedule = schedule
        return parsed
    }

    func commitEdit() {
        guard let id = editing else { return }
        let result = editDraft
        editing = nil
        if let result { store.edit(id, title: result.title, schedule: result.schedule, listName: result.listName, priority: result.priority) }
    }

    func cancelEdit() { editing = nil }

    // MARK: Keyboard

    /// Returns true when the key was used and should not reach the text field.
    func handle(_ key: PanelKey) -> Bool {
        if editing != nil {
            guard key == .escape else { return false }
            cancelEdit()
            return true
        }
        if editingList != nil {
            guard key == .escape else { return false }
            editingList = nil
            return true
        }
        if isWritingNotes {
            guard key == .escape else { return false }
            closeDetail()
            return true
        }
        switch key {
        case .tab:
            guard suggestedList != nil else { return false }
            acceptSuggestion()
            return true
        case .list(let number):
            guard number > 1 else { show(list: nil); return true }
            guard number - 2 < store.lists.count else { return false }
            show(list: store.lists[number - 2].id)
            return true
        case .right:
            guard let selection else { return false }
            if detail != selection { toggleDetail(selection) }
            return true
        case .left:
            guard detail != nil else { return selection != nil }
            closeDetail()
            return true
        case .down:
            moveSelection(by: 1)
            return true
        case .up:
            moveSelection(by: -1)
            return true
        case .undo, .redo:
            // While there is typed text, ⌘Z belongs to the text field.
            guard input.isEmpty else { return false }
            key == .undo ? undo() : redo()
            return true
        case .space, .enter, .delete, .today:
            guard let selection else { return false }
            switch key {
            case .space: toggle(selection)
            case .enter: beginEdit(selection)
            case .today: reschedule(selection, to: .today)
            default: delete(selection)
            }
            return true
        case .escape:
            guard detail != nil else { return false }
            closeDetail()
            return true
        case .other:
            selection = nil // typing goes back to adding a task
            closeDetail()
            return false
        }
    }

    private var visible: [TaskItem] {
        groups.flatMap(\.tasks).filter { !settling.contains($0.id) } + (showsCompleted ? finished : [])
    }

    private func moveSelection(by step: Int) {
        closeDetail()
        let ids = visible.map(\.id)
        guard let selection, let index = ids.firstIndex(of: selection) else {
            if step > 0 { selection = ids.first }
            return
        }
        let next = index + step
        if next < 0 {
            self.selection = nil // back up to the text field
        } else if next < ids.count {
            self.selection = ids[next]
        }
    }

    /// Before a row leaves its place, select its neighbour so the keyboard can carry on.
    private func moveSelectionOff(_ id: UUID) {
        guard selection == id else { return }
        let isOpen = store.open.contains { $0.id == id }
        let ids = visible.filter { $0.isCompleted != isOpen }.map(\.id)
        guard let index = ids.firstIndex(of: id) else { return }
        selection = index + 1 < ids.count ? ids[index + 1] : (index > 0 ? ids[index - 1] : nil)
    }

    private func dropStaleSelection() {
        if !visible.contains(where: { $0.id == selection }) { selection = nil }
    }
}

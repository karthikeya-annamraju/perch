import Foundation
import Observation

/// Keys the panel acts on itself. Everything else goes to the text field.
enum PanelKey {
    case up, down, space, enter, delete, escape, undo, redo, today, other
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
    private let parser: DateParser
    private let clock: () -> Date
    /// How long a finished task stays in place so its tick can be seen.
    private let settleTime: Duration

    var input = "" {
        didSet { if input != oldValue { readInput() } }
    }
    private(set) var draft = ParsedTask(title: "")
    private var ignoresDate = false

    var editText = ""
    var showsCompleted = false
    /// Set when tasks need reminders but macOS won't show them.
    var reminderNotice: String?
    private(set) var selection: UUID?
    private(set) var editing: UUID?
    private(set) var rescheduling: UUID?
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
        parser = DateParser(calendar: calendar, locale: locale)
        now = clock()
    }

    // MARK: What to show

    var groups: [TaskGroup] {
        let tasks = store.open + store.completed.filter { settling.contains($0.id) }
        let bySection = Dictionary(grouping: tasks) { TaskSection($0.schedule, now: now, calendar: calendar) }
        return TaskSection.allCases.compactMap { section in
            bySection[section].map { TaskGroup(section: section, tasks: $0.sorted(by: Self.comesFirst)) }
        }
    }

    var finished: [TaskItem] { store.completed.filter { !settling.contains($0.id) } }

    /// Overdue tasks count too: they still need doing today.
    var leftToday: Int {
        store.open.count { [.overdue, .today].contains(TaskSection($0.schedule, now: now, calendar: calendar)) }
    }

    var isDayDone: Bool {
        leftToday == 0 && store.completed.contains { task in
            guard let done = task.completedAt, task.schedule != nil else { return false }
            return calendar.isDate(done, inSameDayAs: now)
        }
    }

    enum MenuBarState: Equatable {
        case clear, waiting(Int), late(Int)
    }

    var menuBarState: MenuBarState {
        let left = leftToday
        guard left > 0 else { return .clear }
        let isLate = store.open.contains { $0.schedule?.isOverdue(at: now, calendar: calendar) == true }
        return isLate ? .late(left) : .waiting(left)
    }

    /// Tasks with a time today, for the day line.
    var timedToday: [TaskItem] {
        (store.open + store.completed).filter { task in
            task.hasTime && task.dueDate.map { calendar.isDate($0, inSameDayAs: now) } == true
        }
    }

    /// Timed tasks in order, then the rest of that day, then by when they were added.
    private static func comesFirst(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if let x = a.dueDate, let y = b.dueDate {
            if a.hasTime != b.hasTime, Calendar.current.isDate(x, inSameDayAs: y) { return a.hasTime }
            if x != y { return x < y }
        }
        return (a.sortOrder, a.createdAt) < (b.sortOrder, b.createdAt)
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
        rescheduling = nil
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
        if input.isEmpty { ignoresDate = false }
        draft = ignoresDate ? ParsedTask(title: input) : parser.parse(input, now: now)
    }

    /// For when a word like "Friday" was part of the title.
    func ignoreDate() {
        ignoresDate = true
        readInput()
    }

    func submit() {
        guard let id = store.add(draft.title, schedule: draft.schedule) else { return }
        lastAdded = id
        input = ""
        selection = nil
    }

    // MARK: Acting on a task

    func select(_ id: UUID) {
        if editing != id { commitEdit() }
        if rescheduling != id { rescheduling = nil }
        selection = id
    }

    func toggle(_ id: UUID) {
        commitEdit()
        rescheduling = nil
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
        rescheduling = nil
        moveSelectionOff(id)
        store.delete(id)
    }

    func undo() {
        cancelEdit()
        rescheduling = nil
        settling = []
        store.undo()
        dropStaleSelection()
    }

    func redo() {
        cancelEdit()
        rescheduling = nil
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

    func toggleRescheduling(_ id: UUID) {
        commitEdit()
        selection = id
        rescheduling = rescheduling == id ? nil : id
    }

    func reschedule(_ id: UUID, to choice: DateChoice) {
        rescheduling = nil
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

    // MARK: Editing in place

    func beginEdit(_ id: UUID) {
        commitEdit()
        rescheduling = nil
        guard let task = visible.first(where: { $0.id == id }) else { return }
        editText = task.title
        selection = id
        editing = id
    }

    /// The task as it will be saved. Typing a new date moves it; a date already in the title is left as text.
    var editDraft: ParsedTask? {
        guard let id = editing, let task = visible.first(where: { $0.id == id }) else { return nil }
        let parsed = parser.parse(editText, now: now)
        guard var schedule = parsed.schedule, parser.parse(task.title, now: now).schedule == nil else {
            return ParsedTask(title: editText, schedule: task.schedule)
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
        return ParsedTask(title: parsed.title, schedule: schedule, namesDay: parsed.namesDay)
    }

    func commitEdit() {
        guard let id = editing else { return }
        let result = editDraft
        editing = nil
        if let result { store.edit(id, title: result.title, schedule: result.schedule) }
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
        switch key {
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
            guard rescheduling != nil else { return false }
            rescheduling = nil
            return true
        case .other:
            selection = nil // typing goes back to adding a task
            rescheduling = nil
            return false
        }
    }

    private var visible: [TaskItem] {
        groups.flatMap(\.tasks).filter { !settling.contains($0.id) } + (showsCompleted ? finished : [])
    }

    private func moveSelection(by step: Int) {
        rescheduling = nil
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

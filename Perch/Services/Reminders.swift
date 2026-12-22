import AppKit
import UserNotifications

/// Keeps macOS notifications in step with the tasks, and carries out their buttons.
@MainActor
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    private enum Action: String {
        case done, snooze, tomorrow
    }

    private static let category = "task"

    private let session: PanelSession
    private let openTask: (UUID) -> Void
    private let center = UNUserNotificationCenter.current()
    private var syncing: Task<Void, Never>?
    private var isAsking = false

    init(session: PanelSession, openTask: @escaping (UUID) -> Void) {
        self.session = session
        self.openTask = openTask
        super.init()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [
                UNNotificationAction(identifier: Action.done.rawValue, title: "Done"),
                UNNotificationAction(identifier: Action.snooze.rawValue, title: "Snooze 1 hour"),
                UNNotificationAction(identifier: Action.tomorrow.rawValue, title: "Tomorrow"),
            ], intentIdentifiers: []),
        ])
    }

    /// Safe to call often: calls close together become one.
    func sync() {
        syncing?.cancel()
        syncing = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await update()
        }
    }

    private func update() async {
        let reminders = ReminderPlan().reminders(for: session.store.open.map(\.snapshot), now: .now)
        guard await isAllowed(needed: !reminders.isEmpty), !Task.isCancelled else { return }

        center.removeAllPendingNotificationRequests()
        for reminder in reminders {
            do {
                try await center.add(request(for: reminder))
            } catch {
                session.reminderNotice = "Reminders aren’t working: \(error.localizedDescription)"
                return
            }
            if Task.isCancelled { return }
        }
        session.reminderNotice = nil
        await clearFinished()
    }

    /// Asks for permission the first time a task needs a reminder, rather than at first launch.
    private func isAllowed(needed: Bool) async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .denied:
            session.reminderNotice = needed ? "Reminders are off. Turn them on in Settings" : nil
            return false
        case .notDetermined:
            guard needed, !isAsking else { return false }
            isAsking = true
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                isAsking = false
                sync()
            } catch {
                isAsking = false
                session.reminderNotice = "macOS blocked reminders. Turn them on in Settings"
            }
            return false
        default:
            return true
        }
    }

    private func request(for reminder: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.threadIdentifier = reminder.taskID.uuidString
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.date)
        return UNNotificationRequest(identifier: reminder.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    /// Takes notifications for finished or deleted tasks out of Notification Centre.
    private func clearFinished() async {
        let open = Set(session.store.open.map(\.id))
        let stale = await center.deliveredNotifications().map(\.request.identifier).filter { id in
            Reminder.taskID(from: id).map { !open.contains($0) } ?? true
        }
        if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }
    }

    static func openSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Responding

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let id = Reminder.taskID(from: response.notification.request.identifier)
        Task { @MainActor in
            if let id { self.perform(action, on: id) }
        }
        completionHandler()
    }

    /// Without this, macOS hides reminders while the panel is in use.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    private func perform(_ action: String, on id: UUID) {
        switch Action(rawValue: action) {
        case .done: session.finish(id)
        case .snooze: session.snooze(id)
        case .tomorrow: session.postponeToTomorrow(id)
        case nil:
            if action == UNNotificationDefaultActionIdentifier { openTask(id) }
        }
    }
}

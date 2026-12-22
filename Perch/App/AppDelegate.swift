import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    // Not ⌥Space: that is a common Spotlight and launcher shortcut.
    static let togglePanel = Self("togglePanel", initial: .init(.space, modifiers: [.control, .option]))
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var reminders: Reminders?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Tests run inside the app and must never open the real task file.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        let store: TaskStore
        do {
            store = try TaskStore(container: TaskStore.container(at: TaskStore.defaultURL))
        } catch {
            showCannotOpen(error)
            NSApp.terminate(nil)
            return
        }
        NSApp.mainMenu = makeEditMenu()
        let session = PanelSession(store: store)
        let controller = StatusItemController(session: session)
        statusItem = controller

        // Set up during launch, so a button pressed on a reminder while Perch was closed still arrives.
        let reminders = Reminders(session: session) { [weak controller] in controller?.show($0) }
        self.reminders = reminders
        store.didChange = { [weak reminders] in reminders?.sync() }
        controller.didOpen = { [weak reminders] in reminders?.sync() } // notices permission changed in Settings
        reminders.sync()
        KeyboardShortcuts.onKeyDown(for: .togglePanel) { [weak controller] in
            controller?.togglePanel()
        }
    }

    /// Stops rather than starting empty, which would look as if every task had gone.
    private func showCannotOpen(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Perch couldn't open your tasks"
        alert.informativeText = "Nothing has been changed or deleted. Your tasks are stored at:\n\(TaskStore.defaultURL.path)\n\n\(error.localizedDescription)"
        alert.addButton(withTitle: "Quit")
        NSApp.activate()
        alert.runModal()
    }

    /// Never visible in a menu bar app, but text fields need it for ⌘C, ⌘V, ⌘A and ⌘Z.
    private func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let main = NSMenu()
        main.addItem(NSMenuItem()) // slot macOS reserves for the app menu
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }
}

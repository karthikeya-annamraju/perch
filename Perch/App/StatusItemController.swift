import AppKit
import SwiftUI

/// Owns the menu bar icon and the panel that drops from it.
@MainActor
final class StatusItemController: NSObject, NSWindowDelegate {
    private let session: PanelSession
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let hosting: NSHostingView<PanelView>
    private let panel: FloatingPanel
    var didOpen: (() -> Void)?
    private var isOpen = false
    /// Clicking the icon first takes focus from the panel, closing it. This stops that same click reopening it.
    private var closedAt: TimeInterval = 0

    init(session: PanelSession) {
        self.session = session
        hosting = NSHostingView(rootView: PanelView(session: session))
        panel = FloatingPanel(contentView: RoundedView(hosting))
        super.init()

        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        panel.onKey = { [weak session] in session?.handle($0) ?? false }
        hosting.sizingOptions = [] // the window sets the size, see PanelLayout

        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            button.target = self
            button.action = #selector(iconClicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        observeHeight()
        observeIcon()
        keepTime()
    }

    /// Opens the panel on one task, for when its reminder is clicked.
    func show(_ id: UUID) {
        if !isOpen { open() }
        session.reveal(id)
    }

    func togglePanel() { isOpen ? close() : open() }

    @objc private func iconClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            close()
            showMenu()
        } else if isOpen {
            close()
        } else if ProcessInfo.processInfo.systemUptime - closedAt > 0.2 {
            open()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Perch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil // so the next left click reaches iconClicked
    }

    // MARK: Icon

    private func observeIcon() {
        let state = withObservationTracking {
            session.menuBarState
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeIcon() }
        }
        let (symbol, count, help) = switch state {
        case .clear: ("checkmark.circle", 0, "Nothing left today")
        case .waiting(let left): ("circle", left, "\(left) left today")
        case .late(let left): ("exclamationmark.circle", left, "\(left) left today, some overdue")
        }
        guard let button = statusItem.button, button.toolTip != help else { return }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Perch, \(help)")
        image?.isTemplate = true
        button.image = image
        button.title = count > 0 ? " \(count)" : ""
        button.toolTip = help
    }

    /// Keeps the icon and labels right as time passes, even with the panel closed.
    private func keepTime() {
        Task { [weak self] in
            while let session = self?.session {
                session.tick()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    // MARK: Opening and closing

    private func open() {
        isOpen = true
        session.panelDidOpen()
        let frame = targetFrame()
        let animated = !Motion.isReduced
        panel.alphaValue = 0
        panel.setFrame(animated ? frame.offsetBy(dx: 0, dy: 10) : frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        session.panelDidAppear()
        didOpen?()
        statusItem.button?.highlight(true)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.duration
            context.timingFunction = Motion.windowTiming
            panel.animator().alphaValue = 1
            panel.animator().setFrame(frame, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.panel.invalidateShadow() }
        }
    }

    private func close() {
        guard isOpen else { return }
        isOpen = false
        session.panelWillClose()
        closedAt = ProcessInfo.processInfo.systemUptime
        statusItem.button?.highlight(false)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isOpen else { return }
                self.session.panelDidClose()
                self.hosting.layoutSubtreeIfNeeded()
                self.panel.orderOut(nil)
            }
        }
    }

    /// The window's shadow is traced from its contents, so it has to be redrawn as the shape changes.
    func windowDidResize(_ notification: Notification) { panel.invalidateShadow() }

    func windowDidResignKey(_ notification: Notification) { close() }

    // MARK: Placement

    /// Below the icon and kept on screen. The top edge stays put as the content grows.
    private func targetFrame() -> NSRect {
        let icon = statusItem.button?.window?.frame ?? .zero
        let screen = statusItem.button?.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let margin: CGFloat = 8
        // On a short screen the list gives up the space, since it can scroll.
        let size = NSSize(width: PanelLayout.width, height: min(PanelLayout.height(for: session), visible.height - margin * 2))
        let x = min(max(icon.midX - size.width / 2, visible.minX + margin), visible.maxX - size.width - margin)
        return NSRect(x: x, y: visible.maxY - size.height - 6, width: size.width, height: size.height)
    }

    /// Resizes the window with the same timing the rows use, so the glass edge and its contents move together.
    private func observeHeight() {
        withObservationTracking {
            _ = PanelLayout.height(for: session)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeHeight()
                let frame = self.targetFrame()
                guard self.isOpen, frame != self.panel.frame else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = Motion.duration
                    context.timingFunction = Motion.windowTiming
                    self.panel.animator().setFrame(frame, display: true)
                } completionHandler: { [weak self] in
                    MainActor.assumeIsolated { self?.panel.invalidateShadow() }
                }
            }
        }
    }
}

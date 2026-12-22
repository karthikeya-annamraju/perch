import AppKit

/// A borderless panel that accepts typing without activating Perch, so the app behind keeps its place.
final class FloatingPanel: NSPanel {
    var onCancel: (() -> Void)?
    /// Gets first look at each key. Returns true if it used it.
    var onKey: ((PanelKey) -> Bool)?

    init(contentView: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.contentView = contentView
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposingText, let key = PanelKey(event), onKey?(key) == true { return }
        super.sendEvent(event)
    }

    // ⌘ shortcuts arrive here rather than in sendEvent.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let key = PanelKey(event), key.isShortcut, onKey?(key) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// True while an input method (Telugu, Japanese and so on) is part-way through a word and needs these keys itself.
    private var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}

/// Clips everything to the panel's curve. Glass casts a faint shadow of its own, which would otherwise
/// fill the window's square corners and give the whole panel a square outline.
final class RoundedView: NSView {
    init(_ content: NSView) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = PanelLayout.corner
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }
}

extension PanelKey {
    var isShortcut: Bool {
        switch self {
        case .undo, .redo, .today, .list: true
        default: false
        }
    }

    init?(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers.contains(.command) {
            switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
            case ("z", .command): self = .undo
            case ("z", [.command, .shift]): self = .redo
            case ("t", .command): self = .today
            case (let digit?, .command):
                guard let number = Int(digit), (1...9).contains(number) else { return nil }
                self = .list(number)
            default: return nil
            }
            return
        }
        guard modifiers.isDisjoint(with: [.control, .option]) else { return nil }
        switch event.keyCode {
        case 48: self = .tab
        case 123: self = .left
        case 124: self = .right
        case 126: self = .up
        case 125: self = .down
        case 49: self = .space
        case 36, 76: self = .enter
        case 51, 117: self = .delete
        case 53: self = .escape
        default: self = .other
        }
    }
}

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
        if let key = PanelKey(event), [.undo, .redo, .today].contains(key), onKey?(key) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// True while an input method (Telugu, Japanese and so on) is part-way through a word and needs these keys itself.
    private var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}

extension PanelKey {
    init?(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers.contains(.command) {
            switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
            case ("z", .command): self = .undo
            case ("z", [.command, .shift]): self = .redo
            case ("t", .command): self = .today
            default: return nil
            }
            return
        }
        guard modifiers.isDisjoint(with: [.control, .option]) else { return nil }
        switch event.keyCode {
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

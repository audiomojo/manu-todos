import AppKit

/// A view that accepts dropped emails and files. The window and each tile are one; the innermost one under the
/// pointer gets the drop and highlights while something droppable is over it.
class DropTargetView: NSView {
    /// Called with the received attachments (after any promised files have arrived).
    var onDrop: (([Attachment]) -> Void)?
    /// Needed to save promised files.
    var store: TodoStore?
    /// Built fresh for each right-click.
    var contextMenu: (() -> NSMenu)?

    var isHighlighted = false {
        didSet { if isHighlighted != oldValue { highlightChanged() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(DropReceiver.draggedTypes)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Subclasses redraw their highlight here.
    func highlightChanged() {
        wantsLayer = true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = isHighlighted ? NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor : nil
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu?() ?? super.menu(for: event) }

    /// Clicks on the window's background or a tile land here (labels pass them up). Clicking away from a
    /// description being edited ends the edit, which saves it, as in Finder or Notes.
    override func mouseDown(with event: NSEvent) {
        if let window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
        super.mouseDown(with: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { operation(for: sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { operation(for: sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { isHighlighted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { isHighlighted = false }

    private func operation(for sender: NSDraggingInfo) -> NSDragOperation {
        isHighlighted = DropReceiver.canAccept(sender)
        return isHighlighted ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHighlighted = false
        guard let store, DropReceiver.canAccept(sender) else { return false }
        DropReceiver.receive(sender, store: store, completion: dropCompletion())
        return true
    }

    /// What to do with the received attachments.
    func dropCompletion() -> ([Attachment]) -> Void {
        // Held strongly: promised files can arrive after this view has been replaced.
        let onDrop = self.onDrop
        return { attachments in
            if attachments.isEmpty { NSSound.beep() } else { onDrop?(attachments) }
        }
    }
}

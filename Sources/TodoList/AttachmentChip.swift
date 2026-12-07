import AppKit

/// "✉ Quarterly update ×" — click the title to open it, × to remove it.
final class AttachmentChip: NSView {
    static let background = NSColor.quaternaryLabelColor.withAlphaComponent(0.12)

    var onOpen: (() -> Bool)?
    var onRemove: (() -> Void)?

    private let titleButton = NSButton(title: "", target: nil, action: nil)
    private let removeButton = NSButton(title: "", target: nil, action: nil)

    /// `icon`: the file's own icon (16pt), so an app or script looks like one; emails keep the envelope.
    init(attachment: Attachment, isMissing: Bool, icon: NSImage? = nil) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        updateColors()

        let symbol = attachment.kind == .email ? "envelope" : "doc"
        titleButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: attachment.kind == .email ? "Email" : "File")
        if attachment.kind != .email, let icon { titleButton.image = icon }
        titleButton.imagePosition = .imageLeading
        titleButton.title = AttachmentSafety.displayName(attachment.title)
        titleButton.isBordered = false
        titleButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleButton.lineBreakMode = .byTruncatingMiddle
        titleButton.target = self
        titleButton.action = #selector(open)
        titleButton.toolTip = isMissing ? "File not found" : AttachmentSafety.displayName(attachment.title)
        titleButton.alphaValue = isMissing ? 0.4 : 1
        titleButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        removeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Remove")
        removeButton.imageScaling = .scaleProportionallyDown
        removeButton.isBordered = false
        removeButton.contentTintColor = .tertiaryLabelColor
        removeButton.target = self
        removeButton.action = #selector(remove)
        removeButton.toolTip = "Remove"

        let stack = NSStackView(views: [titleButton, removeButton])
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 6, bottom: 2, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: 14),
            removeButton.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = Self.background.cgColor }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    /// The name as shown (for the self-test).
    var shownTitle: String { titleButton.title }
    var shownIcon: NSImage? { titleButton.image }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func open() {
        if onOpen?() != true {
            NSSound.beep()
            titleButton.toolTip = "File not found"
            titleButton.alphaValue = 0.4
        }
    }

    @objc private func remove() { onRemove?() }
}

import AppKit

/// Opens an attachment: emails in Outlook (never Mail, the default .eml handler), everything else in its default app.
@MainActor
enum AttachmentOpener {
    static let outlookBundleID = "com.microsoft.Outlook"

    /// Emails, and any .eml linked from Finder: Mail is the Mac's default for .eml but can't reply as the user.
    static func opensInOutlook(_ attachment: Attachment) -> Bool {
        attachment.kind == .email
            || ((attachment.lastPath ?? attachment.title) as NSString).pathExtension.lowercased() == "eml"
    }

    private static func openInOutlook(_ url: URL) {
        if let outlook = NSWorkspace.shared.urlForApplication(withBundleIdentifier: outlookBundleID) {
            NSWorkspace.shared.open([url], withApplicationAt: outlook, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// False if there's nothing to open (the file was deleted or moved to the Trash).
    @discardableResult
    static func open(_ attachment: Attachment, in todoID: UUID, store: TodoStore) -> Bool {
        switch attachment.kind {
        case .email:
            guard let url = store.url(for: attachment), FileManager.default.fileExists(atPath: url.path) else { return false }
            openInOutlook(url)
            return true
        case .savedCopy:
            guard let url = store.url(for: attachment), FileManager.default.fileExists(atPath: url.path) else { return false }
            return NSWorkspace.shared.open(url)
        case .file:
            guard let (url, refreshed) = FileLink.resolve(attachment) else { return false }
            if refreshed != nil || attachment.lastPath != url.path {
                var updated = attachment
                updated.bookmark = refreshed ?? attachment.bookmark
                updated.lastPath = url.path
                updated.title = url.lastPathComponent
                store.updateAttachment(updated, in: todoID)
            }
            if opensInOutlook(updatedTitle(attachment, url)) { openInOutlook(url); return true }
            return NSWorkspace.shared.open(url)
        }
    }

    private static func updatedTitle(_ attachment: Attachment, _ url: URL) -> Attachment {
        var copy = attachment
        copy.lastPath = url.path
        return copy
    }
}

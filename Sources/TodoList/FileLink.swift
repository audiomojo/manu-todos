import Foundation

/// A link to a file the user dropped from Finder. The bookmark follows the file when it's moved or renamed;
/// the file itself is never copied, changed or deleted.
enum FileLink {
    static func make(for url: URL) -> Attachment? {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return Attachment(id: UUID(), kind: .file, title: url.lastPathComponent, storedPath: nil,
                          bookmark: try? url.bookmarkData(), lastPath: url.path)
    }

    /// Where the file is now, and a fresh bookmark if the old one went stale. Nil if it's gone or in the Trash.
    static func resolve(_ attachment: Attachment) -> (url: URL, refreshedBookmark: Data?)? {
        if let bookmark = attachment.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale), isUsable(url) {
                return (url, stale ? try? url.bookmarkData() : nil)
            }
        }
        if let path = attachment.lastPath {
            let url = URL(fileURLWithPath: path)
            if isUsable(url) { return (url, try? url.bookmarkData()) }
        }
        return nil
    }

    private static func isUsable(_ url: URL) -> Bool {
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path + "/"
        return FileManager.default.fileExists(atPath: url.path) && !url.standardizedFileURL.path.hasPrefix(trash)
    }
}

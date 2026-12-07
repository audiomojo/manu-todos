import AppKit

/// Turns a drop into attachments: Finder files become links; promised files (an email dragged from Outlook,
/// an attachment dragged out of an email, an image from a browser) are saved into the app's data folder.
///
/// New Outlook cancels its promise if any drag data is read before the promise is received, so this only
/// checks which types are present and reads nothing else first.
@MainActor
enum DropReceiver {
    static let draggedTypes: [NSPasteboard.PasteboardType] =
        NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) } + [.fileURL]

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "TodoList.file-promises"
        return queue
    }()

    static func canAccept(_ info: NSDraggingInfo) -> Bool {
        let pasteboard = info.draggingPasteboard
        return pasteboard.availableType(from: [.fileURL]) != nil
            || pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
    }

    /// Calls `completion` once, on the main actor, with whatever was received, in drop order.
    static func receive(_ info: NSDraggingInfo, store: TodoStore, completion: @escaping @MainActor ([Attachment]) -> Void) {
        let pasteboard = info.draggingPasteboard

        // Finder files (and anything else offering real file URLs) are linked, not copied.
        if pasteboard.availableType(from: [.fileURL]) != nil {
            let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            completion(urls.compactMap(FileLink.make))
            return
        }

        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
            as? [NSFilePromiseReceiver] ?? []
        guard !receivers.isEmpty else { completion([]); return }

        let group = DispatchGroup()
        let lock = NSLock()
        var received: [(order: Int, url: URL)] = []
        var order = 0
        var stagingFolders: [URL] = []
        for receiver in receivers {
            let staging = store.root.appendingPathComponent("incoming").appendingPathComponent(UUID().uuidString)
            try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            stagingFolders.append(staging)
            let expected = max(receiver.fileTypes.count, 1)
            let base = order
            order += expected
            var delivered = 0
            for _ in 0..<expected { group.enter() }
            receiver.receivePromisedFiles(atDestination: staging, options: [:], operationQueue: queue) { url, error in
                lock.lock()
                let index = delivered
                delivered += 1
                if error == nil, index < expected { received.append((base + index, url)) }
                lock.unlock()
                if error != nil { NSLog("To Do List: drop failed: \(String(describing: error))") }
                if index < expected { group.leave() }
            }
        }
        // Don't wait forever on a source that never delivers.
        let folders = stagingFolders
        DispatchQueue.global().async {
            _ = group.wait(timeout: .now() + 30)
            lock.lock()
            let files = received.sorted { $0.order < $1.order }.map(\.url)
            lock.unlock()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    completion(files.compactMap { keep($0, stagingFolders: folders, store: store) })
                    folders.forEach { try? FileManager.default.removeItem(at: $0) }
                }
            }
        }
    }

    /// Moves a received file from staging into `emails/` or `copies/` and describes it. Only a real file or folder
    /// sitting directly in one of this drop's staging folders is taken; a drag source can't point it elsewhere.
    static func keep(_ staged: URL, stagingFolders: [URL], store: TodoStore) -> Attachment? {
        let parent = staged.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard stagingFolders.contains(where: { $0.resolvingSymlinksInPath().path == parent }),
              (try? staged.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
              FileManager.default.fileExists(atPath: staged.path) else {
            NSLog("To Do List: ignored a dropped file outside staging: \(staged.lastPathComponent)")
            return nil
        }
        let kind = DropClassifier.kind(forPromisedFileName: staged.lastPathComponent)
        let folder = store.newStorageFolder(kind == .email ? .email : .savedCopy)
        let destination = folder.appendingPathComponent(staged.lastPathComponent)
        do {
            try FileManager.default.moveItem(at: staged, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            NSLog("To Do List: couldn't keep dropped file: \(error)")
            return nil
        }
        AttachmentSafety.markDownloaded(destination)
        let relative = "\(folder.deletingLastPathComponent().lastPathComponent)/\(folder.lastPathComponent)/\(destination.lastPathComponent)"
        switch kind {
        case .email:
            return Attachment(id: UUID(), kind: .email, title: EmailFile.attachmentTitle(forEmailAt: destination),
                              storedPath: relative, bookmark: nil, lastPath: nil)
        case .savedCopy:
            return Attachment(id: UUID(), kind: .savedCopy, title: destination.lastPathComponent,
                              storedPath: relative, bookmark: nil, lastPath: nil)
        }
    }
}

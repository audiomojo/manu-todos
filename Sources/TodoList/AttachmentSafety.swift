import AppKit
import UniformTypeIdentifiers

/// Guards around files that came from someone else: an email attachment or a web download dragged onto a to-do.
enum AttachmentSafety {
    /// Types that run code or take you somewhere when opened: apps, scripts, installers, disk images,
    /// archives (which can hold either) and Finder/internet location files.
    private static let riskyTypes: [UTType] = [
        .application, .applicationBundle, .executable, .unixExecutable, .script, .shellScript, .archive, .diskImage,
        .internetShortcut, .internetLocation,
    ] + ["com.apple.installer-package-archive", "com.apple.terminal.shell-script", "com.apple.applescript.script",
         "com.apple.applescript.script-bundle", "com.apple.automator-workflow", "com.sun.java-archive"]
        .compactMap { UTType($0) }

    /// Belt and braces for types the system may not know by name.
    private static let riskyExtensions: Set<String> = [
        "app", "command", "terminal", "tool", "sh", "bash", "zsh", "csh", "ksh", "py", "pl", "rb", "js", "jxa",
        "pkg", "mpkg", "dmg", "jar", "scpt", "scptd", "applescript", "workflow", "action", "fileloc", "inetloc",
        "webloc", "url", "prefpane", "osax", "kext", "plugin", "zip", "tar", "gz", "tgz", "7z", "rar", "xip",
    ]

    static func isRisky(_ url: URL) -> Bool {
        if riskyExtensions.contains(url.pathExtension.lowercased()) { return true }
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isPackageKey, .isExecutableKey, .isDirectoryKey])
        if values?.isPackage == true { return true }
        if values?.isDirectory != true, values?.isExecutable == true { return true }
        guard let type = values?.contentType ?? UTType(filenameExtension: url.pathExtension) else { return false }
        return riskyTypes.contains { type.conforms(to: $0) }
    }

    /// Right-to-left overrides and other invisible direction marks can make "Invoice<RLO>fdp.terminal" read
    /// as "Invoicelanimret.pdf"; drop them from anything shown.
    static func displayName(_ name: String) -> String {
        let hidden: Set<UInt32> = [0x200E, 0x200F, 0x061C, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069]
        return String(String.UnicodeScalarView(name.unicodeScalars.filter { !hidden.contains($0.value) }))
    }

    /// Marks a file the app saved from a drop as downloaded, so Gatekeeper checks it before anything in it runs.
    /// Keeps the mark the sending app (Outlook, a browser) set, if any.
    static func markDownloaded(_ url: URL) {
        var url = url
        if (try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties != nil { return }
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
            kLSQuarantineAgentNameKey as String: "To Do List",
        ]
        try? url.setResourceValues(values)
    }
}

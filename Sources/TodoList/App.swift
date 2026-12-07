import AppKit

@main
@MainActor
enum App {
    static let delegate = AppDelegate()

    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(runSelfTest() ? 0 : 1)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot-repeat"), index + 1 < CommandLine.arguments.count {
            _ = NSApplication.shared
            renderRepeatSnapshot(to: CommandLine.arguments[index + 1], dark: CommandLine.arguments.contains("--dark"))
            exit(0)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
            _ = NSApplication.shared
            renderSnapshot(to: CommandLine.arguments[index + 1], dark: CommandLine.arguments.contains("--dark"))
            exit(0)
        }

        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

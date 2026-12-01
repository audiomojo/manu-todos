// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TodoList",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "TodoList", path: "Sources/TodoList")
    ]
)

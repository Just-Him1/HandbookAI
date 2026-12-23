// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HandbookAI",
    platforms: [.macOS(.v14)],
    targets: [
        // Documents, citations and the Claude Code connection. No UI.
        .target(name: "HandbookCore"),
        // The Mac app.
        .executableTarget(name: "HandbookAI", dependencies: ["HandbookCore"]),
        // Command-line checks: run ./test.sh
        .executableTarget(name: "handbook-check", dependencies: ["HandbookCore"]),
    ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeLimitMonitor",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClaudeLimitMonitor",
            path: "Sources/ClaudeLimitMonitor"
        )
    ]
)

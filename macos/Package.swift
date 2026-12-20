// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WuwaApp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "WuwaApp", path: "Sources/WuwaApp")
    ]
)

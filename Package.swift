// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Shellgrove",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Console"),
        .executableTarget(name: "Explorer", dependencies: ["Console"]),
        .testTarget(name: "ExplorerTests", dependencies: ["Explorer"])
    ]
)

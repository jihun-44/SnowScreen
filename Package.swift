// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnowScreen",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SnowCore"),
        .testTarget(name: "SnowCoreTests", dependencies: ["SnowCore"]),
    ]
)

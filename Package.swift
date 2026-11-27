// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnowScreen",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SnowCore"),
        .target(name: "SnowRender", dependencies: ["SnowCore"]),
        .executableTarget(name: "SnowScreen", dependencies: ["SnowCore", "SnowRender"]),
        .testTarget(name: "SnowCoreTests", dependencies: ["SnowCore"]),
        .testTarget(name: "SnowRenderTests", dependencies: ["SnowCore", "SnowRender"]),
    ]
)

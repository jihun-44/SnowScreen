// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnowScreen",
    platforms: [.macOS(.v14)],
    dependencies: [
        // checks GitHub releases and installs a new version after the user agrees
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "SnowCore"),
        .target(name: "SnowRender", dependencies: ["SnowCore"]),
        .executableTarget(name: "SnowScreen", dependencies: [
            "SnowCore", "SnowRender", .product(name: "Sparkle", package: "Sparkle"),
        ]),
        .testTarget(name: "SnowCoreTests", dependencies: ["SnowCore"]),
        .testTarget(name: "SnowRenderTests", dependencies: ["SnowCore", "SnowRender"]),
    ]
)

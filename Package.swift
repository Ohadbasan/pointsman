// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Pointsman",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PointsmanCore", targets: ["PointsmanCore"]),
        .executable(name: "Pointsman", targets: ["PointsmanApp"]),
        .executable(name: "Sink", targets: ["Sink"]),
        .executable(name: "pmprobe", targets: ["pmprobe"]),
    ],
    targets: [
        // Pure routing logic: no AppKit, fully unit-tested.
        .target(name: "PointsmanCore"),
        // Menu-bar agent that receives kAEGetURL and launches the destination.
        .executableTarget(name: "PointsmanApp", dependencies: ["PointsmanCore"]),
        // Test-only receiver app used to measure the router's added latency.
        .executableTarget(name: "Sink"),
        // CLI for experiments: send URLs, benchmark, resolve handlers.
        .executableTarget(name: "pmprobe", dependencies: ["PointsmanCore"]),
        .testTarget(
            name: "PointsmanCoreTests",
            dependencies: ["PointsmanCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)

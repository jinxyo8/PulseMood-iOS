// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulseMoodCore",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [
        .library(name: "PulseMoodCore", targets: ["PulseMoodCore"]),
        .executable(name: "pulsemood-audit", targets: ["pulsemood-audit"]),
    ],
    targets: [
        .target(name: "PulseMoodCore"),
        .executableTarget(name: "pulsemood-audit", dependencies: ["PulseMoodCore"]),
        // How often the notes on gradual change and the recovery results are wrong or missing, on made-up numbers. Not part of the app.
        .executableTarget(name: "pulsemood-simulation", dependencies: ["PulseMoodCore"]),
        .testTarget(name: "PulseMoodCoreTests", dependencies: ["PulseMoodCore"]),
    ]
)

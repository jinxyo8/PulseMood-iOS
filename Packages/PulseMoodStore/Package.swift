// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulseMoodStore",
    // The app uses it on the iPhone only. macOS is here so the tests run without a simulator.
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "PulseMoodStore", targets: ["PulseMoodStore"])],
    dependencies: [.package(path: "../PulseMoodCore")],
    targets: [
        .target(name: "PulseMoodStore", dependencies: ["PulseMoodCore"]),
        .executableTarget(name: "pulsemood-measure", dependencies: ["PulseMoodStore", "PulseMoodCore"]),
        .testTarget(name: "PulseMoodStoreTests", dependencies: ["PulseMoodStore", "PulseMoodCore"]),
    ]
)

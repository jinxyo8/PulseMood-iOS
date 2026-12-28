// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulseMoodIngestion",
    platforms: [.iOS(.v18), .watchOS(.v11)],
    products: [.library(name: "PulseMoodIngestion", targets: ["PulseMoodIngestion"])],
    dependencies: [.package(path: "../PulseMoodCore")],
    targets: [.target(name: "PulseMoodIngestion", dependencies: ["PulseMoodCore"])]
)

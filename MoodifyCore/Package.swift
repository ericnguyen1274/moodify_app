// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MoodifyCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "MoodifyCore", targets: ["MoodifyCore"])],
    targets: [
        .target(name: "MoodifyCore", path: "Sources"),
        .testTarget(name: "MoodifyCoreTests", dependencies: ["MoodifyCore"], path: "Tests"),
    ]
)

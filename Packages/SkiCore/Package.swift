// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SkiCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v13)],
    products: [
        .library(name: "SkiCore", targets: ["SkiCore"])
    ],
    targets: [
        .target(name: "SkiCore"),
        .testTarget(name: "SkiCoreTests", dependencies: ["SkiCore"])
    ]
)

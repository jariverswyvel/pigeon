// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonCore",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonCore", targets: ["PigeonCore"])
    ],
    targets: [
        .target(name: "PigeonCore"),
        .testTarget(name: "PigeonCoreTests", dependencies: ["PigeonCore"])
    ],
    swiftLanguageModes: [.v6]
)

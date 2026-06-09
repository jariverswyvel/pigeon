// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonUI",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonUI", targets: ["PigeonUI"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(path: "../PigeonSync")
    ],
    targets: [
        .target(
            name: "PigeonUI",
            dependencies: [
                "PigeonCore",
                "PigeonSync"
            ]
        ),
        .testTarget(name: "PigeonUITests", dependencies: ["PigeonUI"])
    ],
    swiftLanguageModes: [.v6]
)

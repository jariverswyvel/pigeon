// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonSync",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonSync", targets: ["PigeonSync"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(path: "../PigeonStorage"),
        .package(path: "../PigeonAuth"),
        .package(path: "../PigeonGmail")
    ],
    targets: [
        .target(
            name: "PigeonSync",
            dependencies: [
                "PigeonCore",
                "PigeonStorage",
                "PigeonAuth",
                "PigeonGmail"
            ]
        ),
        .testTarget(name: "PigeonSyncTests", dependencies: ["PigeonSync"])
    ],
    swiftLanguageModes: [.v6]
)

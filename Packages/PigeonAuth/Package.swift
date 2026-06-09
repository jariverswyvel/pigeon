// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonAuth",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonAuth", targets: ["PigeonAuth"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess", from: "4.2.2")
    ],
    targets: [
        .target(
            name: "PigeonAuth",
            dependencies: [
                "PigeonCore",
                "KeychainAccess"
            ]
        ),
        .testTarget(
            name: "PigeonAuthTests",
            dependencies: ["PigeonAuth"]
        )
    ],
    swiftLanguageModes: [.v6]
)

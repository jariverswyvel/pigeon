// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonGmail",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonGmail", targets: ["PigeonGmail"])
    ],
    dependencies: [
        .package(path: "../PigeonCore")
    ],
    targets: [
        .target(name: "PigeonGmail", dependencies: ["PigeonCore"]),
        .testTarget(name: "PigeonGmailTests", dependencies: ["PigeonGmail"])
    ],
    swiftLanguageModes: [.v6]
)

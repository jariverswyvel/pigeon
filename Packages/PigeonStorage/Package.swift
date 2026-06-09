// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonStorage",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonStorage", targets: ["PigeonStorage"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "6.29.0")
    ],
    targets: [
        .target(
            name: "PigeonStorage",
            dependencies: [
                "PigeonCore",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "PigeonStorageTests",
            dependencies: ["PigeonStorage"]
        )
    ],
    swiftLanguageModes: [.v6]
)

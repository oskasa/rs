// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PocketRisuCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PocketRisuCore", targets: ["PocketRisuCore"]),
    ],
    targets: [
        .target(name: "PocketRisuCore"),
        .testTarget(
            name: "PocketRisuCoreTests",
            dependencies: ["PocketRisuCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)

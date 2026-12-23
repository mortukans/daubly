// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DaublyCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DaublyCore", targets: ["DaublyCore"])
    ],
    targets: [
        .target(name: "DaublyCore"),
        .testTarget(
            name: "DaublyCoreTests",
            dependencies: ["DaublyCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)

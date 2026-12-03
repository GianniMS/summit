// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Summit",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Summit", targets: ["Summit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "SummitCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .executableTarget(
            name: "Summit",
            dependencies: ["SummitCore"]
        ),
        .testTarget(
            name: "SummitCoreTests",
            dependencies: ["SummitCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)

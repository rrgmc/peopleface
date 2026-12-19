// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "PeopleFaceCore",
    // macOS is here only to run the tests with `swift test`.
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PeopleFaceCore", targets: ["PeopleFaceCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
    ],
    targets: [
        .target(
            name: "PeopleFaceCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(
            name: "PeopleFaceCoreTests",
            dependencies: ["PeopleFaceCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)

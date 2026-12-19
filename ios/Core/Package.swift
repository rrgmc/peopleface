// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "PeopleFaceCore",
    // macOS is here only to run the tests with `swift test`.
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PeopleFaceCore", targets: ["PeopleFaceCore"]),
        // Apart from the rest, so the share extension does not carry the database and its libraries.
        .library(name: "PictureInbox", targets: ["PictureInbox"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21"),
    ],
    targets: [
        .target(
            name: "PeopleFaceCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .target(name: "PictureInbox"),
        .testTarget(name: "PictureInboxTests", dependencies: ["PictureInbox"]),
        .testTarget(
            name: "PeopleFaceCoreTests",
            dependencies: ["PeopleFaceCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")]
        ),
    ],
    swiftLanguageModes: [.v6]
)

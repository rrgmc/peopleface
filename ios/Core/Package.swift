// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeopleFaceCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PeopleFaceCore", targets: ["PeopleFaceCore"]),
    ],
    targets: [
        .target(name: "PeopleFaceCore"),
        .testTarget(name: "PeopleFaceCoreTests", dependencies: ["PeopleFaceCore"]),
    ]
)

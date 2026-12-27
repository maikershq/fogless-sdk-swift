// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FoglessSDK",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9),
    ],
    products: [
        .library(name: "FoglessSDK", targets: ["FoglessSDK"]),
    ],
    targets: [
        .target(name: "FoglessSDK"),
        .testTarget(name: "FoglessSDKTests", dependencies: ["FoglessSDK"]),
    ]
)

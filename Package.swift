// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GifGenerator",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "GifCore"),
        .executableTarget(name: "GifGenerator", dependencies: ["GifCore"]),
        .testTarget(name: "GifCoreTests", dependencies: ["GifCore"]),
    ],
    swiftLanguageModes: [.v5]
)

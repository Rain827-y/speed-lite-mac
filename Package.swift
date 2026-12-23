// swift-tools-version: 5.9
import PackageDescription

// The app itself is built by Xcode. The package runs the independent core tests.
let package = Package(
    name: "SpeedLiteCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "SpeedLiteCore", path: "SpeedLite/Core"),
        .testTarget(name: "SpeedLiteCoreTests", dependencies: ["SpeedLiteCore"], path: "Tests")
    ]
)

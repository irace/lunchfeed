// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "BearfeedCore",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "BearfeedCore", targets: ["BearfeedCore"])],
    targets: [
        .target(name: "BearfeedCore"),
        .testTarget(name: "BearfeedCoreTests", dependencies: ["BearfeedCore"])
    ],
    swiftLanguageModes: [.v6]
)

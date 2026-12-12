// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PlaybackCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "PlaybackCore", targets: ["PlaybackCore"])],
    targets: [
        .target(name: "PlaybackCore"),
        .testTarget(name: "PlaybackCoreTests", dependencies: ["PlaybackCore"], resources: [.process("Fixtures")])
    ]
)

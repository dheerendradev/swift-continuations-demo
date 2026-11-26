// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ContinuationsDemo",
    platforms: [.macOS(.v15), .iOS(.v18)],
    targets: [
        .target(name: "ContinuationsDemo"),
        .testTarget(name: "ContinuationsDemoTests", dependencies: ["ContinuationsDemo"]),
    ]
)

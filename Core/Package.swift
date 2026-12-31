// swift-tools-version: 6.0
import PackageDescription

// Everything that can be decided without a phone: reading files, choosing servers,
// settings and routes. No Apple UI, so it is tested on Linux as well.
let package = Package(
    name: "LoopwayCore",
    platforms: [.iOS("26.0"), .macOS(.v15)],
    products: [.library(name: "LoopwayCore", targets: ["LoopwayCore"])],
    targets: [
        .target(name: "LoopwayCore"),
        .testTarget(name: "LoopwayCoreTests", dependencies: ["LoopwayCore"]),
    ]
)

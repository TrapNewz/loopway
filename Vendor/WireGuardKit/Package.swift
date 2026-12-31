// swift-tools-version: 5.9
// Swift 5 mode on purpose: this is WireGuard's code, changed as little as possible.
import PackageDescription

let package = Package(
    name: "WireGuardKit",
    platforms: [.iOS("26.0")],
    products: [.library(name: "WireGuardKit", targets: ["WireGuardKit"])],
    targets: [
        .target(name: "WireGuardKit", dependencies: ["WireGuardKitGo", "WireGuardKitC"]),
        .target(name: "WireGuardKitC", publicHeadersPath: "."),
        // Only the header. The library itself is built by Tunnel/build.sh.
        .target(name: "WireGuardKitGo", publicHeadersPath: ".", linkerSettings: [.linkedLibrary("wg-go")]),
    ]
)

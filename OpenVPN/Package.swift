// swift-tools-version: 6.0
import PackageDescription

// Only the header. The library itself is built by `build.sh`.
let package = Package(
    name: "OpenVPN",
    platforms: [.iOS("26.0")],
    products: [.library(name: "COpenVPN", targets: ["COpenVPN"])],
    targets: [.target(name: "COpenVPN", linkerSettings: [.linkedLibrary("ovpn"), .linkedLibrary("c++")])]
)

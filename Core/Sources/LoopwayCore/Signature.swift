import Foundation

/// What the profile an app was signed with allows.
public enum Signature {
    public enum VPN: Equatable, Sendable {
        case allowed, missing
        /// There is no profile to look at, as in the simulator.
        case unknown
    }

    static let entitlement = "com.apple.developer.networking.networkextension"

    /// Reads `embedded.mobileprovision`: a property list inside a signed envelope.
    public static func vpn(profile: Data?) -> VPN {
        guard let profile, let start = profile.range(of: Data("<?xml".utf8)),
            let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
            let list = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil),
            let entitlements = (list as? [String: Any])?["Entitlements"] as? [String: Any]
        else { return .unknown }
        // Feather users also have certificates for everything ("*").
        let values = entitlements[entitlement].map { ($0 as? [String]) ?? [($0 as? String) ?? ""] } ?? []
        return values.contains { $0 == "packet-tunnel-provider" || $0 == "*" } ? .allowed : .missing
    }
}

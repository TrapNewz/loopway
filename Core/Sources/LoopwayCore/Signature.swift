import Foundation

/// What the profile an app was signed with allows.
public enum Signature {
    public enum VPN: Equatable, Sendable {
        case allowed, missing
        /// There is no profile to look at, as in the simulator.
        case unknown
    }

    static let entitlement = "com.apple.developer.networking.networkextension"

    /// Whether a profile is meant for this bundle ID. Its own is like `TEAM.com.example.app`
    /// or `TEAM.*`. Nothing if there is no profile to look at.
    ///
    /// The VPN part of an app has an ID of its own. A profile for the app alone doesn't fit it,
    /// and then iOS refuses to start it.
    public static func covers(_ bundleID: String, profile: Data?) -> Bool? {
        guard let whole = entitlements(profile)?["application-identifier"] as? String, let dot = whole.firstIndex(of: ".") else { return nil }
        let pattern = whole[whole.index(after: dot)...]
        guard pattern.hasSuffix("*") else { return pattern == bundleID }
        return bundleID.hasPrefix(pattern.dropLast())
    }

    /// Reads `embedded.mobileprovision`: a property list inside a signed envelope.
    public static func vpn(profile: Data?) -> VPN {
        guard let entitlements = entitlements(profile) else { return .unknown }
        // Feather users also have certificates for everything ("*").
        let values = entitlements[entitlement].map { ($0 as? [String]) ?? [($0 as? String) ?? ""] } ?? []
        return values.contains { $0 == "packet-tunnel-provider" || $0 == "*" } ? .allowed : .missing
    }

    private static func entitlements(_ profile: Data?) -> [String: Any]? {
        guard let profile, let start = profile.range(of: Data("<?xml".utf8)),
            let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
            let list = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil),
            let entitlements = (list as? [String: Any])?["Entitlements"] as? [String: Any]
        else { return nil }
        return entitlements
    }
}

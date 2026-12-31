import Foundation

public enum Mode: String, Codable, Sendable, CaseIterable {
    case vpnAndLoopback, vpnOnly, loopbackOnly

    public var hasVPN: Bool { self != .loopbackOnly }
    public var hasLoopback: Bool { self != .vpnOnly }
}

public struct DNSChoice: Hashable, Codable, Sendable {
    public var ads = false
    public var trackers = false
    public var malware = false
    /// Addresses typed by the user. They win over the filters.
    public var custom: [String] = []

    public init(ads: Bool = false, trackers: Bool = false, malware: Bool = false, custom: [String] = []) {
        (self.ads, self.trackers, self.malware, self.custom) = (ads, trackers, malware, custom)
    }

    /// Mullvad's filters are one address each: ads count 1, trackers 2, malware 4.
    /// https://mullvad.net/en/blog/adding-another-layer-malware-dns-blocking
    public func servers(usual: [String]) -> [String] {
        let valid = custom.filter { IPRange($0) != nil && !$0.contains("/") }
        if !valid.isEmpty { return valid }
        let filter = (ads ? 1 : 0) + (trackers ? 2 : 0) + (malware ? 4 : 0)
        if filter > 0 { return ["100.64.0.\(filter)"] }
        // Mullvad's own, inside the tunnel, so that lookups never leave it.
        return usual.isEmpty ? ["10.64.0.1"] : usual
    }

    /// "1.1.1.1, 9.9.9.9" as addresses, or nothing if one of them is wrong.
    public static func parse(_ text: String) -> [String]? {
        let parts = text.split(whereSeparator: { ", ;\n".contains($0) }).map(String.init)
        guard parts.count <= 4, parts.allSatisfy({ IPRange($0) != nil && !$0.contains("/") }) else { return nil }
        return parts
    }
}

/// What the tunnel has to know.
public struct TunnelSettings: Hashable, Codable, Sendable {
    public var mode = Mode.vpnAndLoopback
    public var dns = DNSChoice()
    public var allowsLocalNetwork = true
    public var blocksWithoutVPN = false
    public init() {}
}

/// When the VPN starts by itself.
public struct AutoConnect: Hashable, Codable, Sendable {
    public var onWiFi = false
    public var onMobileData = false
    /// Names of Wi-Fi networks where it stays off.
    public var except: [String] = []
    public init() {}

    public var isOn: Bool { onWiFi || onMobileData }

    public enum Network: Equatable, Sendable { case wiFi, mobileData }
    public enum Rule: Equatable, Sendable {
        case leaveAlone([String])
        case connect(Network)
        case leaveAloneOn(Network)
    }

    /// In the order iOS checks them: the first one that fits counts.
    public var rules: [Rule] {
        guard isOn else { return [] }
        let names = except.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (onWiFi && !names.isEmpty ? [.leaveAlone(names)] : [])
            + [onWiFi ? .connect(.wiFi) : .leaveAloneOn(.wiFi), onMobileData ? .connect(.mobileData) : .leaveAloneOn(.mobileData)]
    }
}

/// The addresses and routes the tunnel asks iOS for.
public struct NetworkPlan: Equatable, Sendable {
    public var addresses: [IPRange] = []
    public var included: [IPRange] = []
    public var excluded: [IPRange] = []
    public var dns: [String] = []
    public var mtu = 1280

    public static let loopback = "10.7.0.1"
    /// What the phone is called when only the loopback runs.
    public static let ownAddress = "10.7.0.0"
    /// Networks at home, and the ways devices there find each other.
    static let local = [
        "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32",
        "fe80::/10", "fc00::/7", "ff00::/8",
    ]

    public init(settings: TunnelSettings, identity: Identity?) {
        guard settings.mode.hasVPN, let identity else {
            // Nothing but this one address goes into the tunnel. No DNS either, or lookups
            // would end here.
            addresses = Self.ranges(["\(Self.ownAddress)/32"])
            included = Self.ranges(["\(Self.loopback)/32"])
            return
        }
        addresses = identity.addresses.compactMap(IPRange.init)
        dns = settings.dns.servers(usual: identity.dns)
        // The most exact route wins. Mullvad's DNS and the loopback have addresses like those
        // at home, so they get routes of their own.
        // A DNS server of the user's own at home is only reachable there, though.
        let isHome = { (address: String) in
            settings.allowsLocalNetwork && settings.dns.custom.contains(address) && Self.ranges(Self.local).contains { $0.contains(address) }
        }
        included = Self.ranges(["0.0.0.0/0", "::/0"] + dns.filter { !isHome($0) }) + (settings.mode.hasLoopback ? Self.ranges(["\(Self.loopback)/32"]) : [])
        if settings.allowsLocalNetwork { excluded = Self.ranges(Self.local) }
    }

    private static func ranges(_ texts: [String]) -> [IPRange] { texts.compactMap(IPRange.init) }
}

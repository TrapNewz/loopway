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
    // These three are optional, because settings saved by 0.1.0 don't have them.
    /// Whether `chosen` replaces the DNS of the VPN file.
    public var overrides: Bool?
    public var server: DNSServer?
    public var way: DNSWay?

    public init(ads: Bool = false, trackers: Bool = false, malware: Bool = false, custom: [String] = [], overrides: Bool? = nil, server: DNSServer? = nil, way: DNSWay? = nil) {
        (self.ads, self.trackers, self.malware, self.custom) = (ads, trackers, malware, custom)
        (self.overrides, self.server, self.way) = (overrides, server, way)
    }

    /// In 0.1.0 typed addresses always replaced the others.
    public var isOverriding: Bool { overrides ?? !custom.isEmpty }

    /// What was picked, also while the override is off.
    public var chosen: DNSServer? { server ?? (custom.isEmpty ? nil : .typed(TypedDNS(kind: .plain, addresses: custom))) }

    /// Mullvad's own, inside the tunnel, so that lookups never leave it.
    static let usualServer = "10.64.0.1"

    /// The addresses that answer.
    public func servers(usual: [String]) -> [String] { plan(usual: usual).addresses }

    /// Who answers, and how. `reaches` says whether an address can be used at all. Without a valid
    /// one it's the VPN's own server: no DNS would mean no internet.
    func plan(usual: [String], reaches: (String) -> Bool = { _ in true }) -> DNSPlan {
        if isOverriding, var plan = chosen?.plan(way ?? .https) {
            plan.addresses = plan.addresses.filter(reaches)
            if !plan.addresses.isEmpty { return plan }
        }
        // Mullvad's filters are one address each: ads count 1, trackers 2, malware 4.
        // https://mullvad.net/en/blog/adding-another-layer-malware-dns-blocking
        let filter = (ads ? 1 : 0) + (trackers ? 2 : 0) + (malware ? 4 : 0)
        if filter > 0 { return DNSPlan(addresses: ["100.64.0.\(filter)"]) }
        return DNSPlan(addresses: usual.isEmpty ? [Self.usualServer] : usual)
    }

    /// "1.1.1.1, 9.9.9.9" as addresses, or nothing if one of them is wrong.
    public static func parse(_ text: String) -> [String]? {
        let parts = text.split(whereSeparator: { ", ;\n".contains($0) }).map(String.init)
        guard parts.count <= 4, parts.allSatisfy({ IPRange($0) != nil && !$0.contains("/") }) else { return nil }
        return parts
    }
}

extension DNSChoice {
    /// What this version doesn't understand counts as not chosen, so that it doesn't take all the
    /// other settings with it.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            ads: (try? box.decode(Bool.self, forKey: .ads)) ?? false, trackers: (try? box.decode(Bool.self, forKey: .trackers)) ?? false,
            malware: (try? box.decode(Bool.self, forKey: .malware)) ?? false, custom: (try? box.decode([String].self, forKey: .custom)) ?? [],
            overrides: try? box.decode(Bool.self, forKey: .overrides), server: try? box.decode(DNSServer.self, forKey: .server),
            way: try? box.decode(DNSWay.self, forKey: .way))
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
    /// How lookups travel to them.
    public var dnsKind = TypedDNS.Kind.plain
    /// A server that answers plain lookups and is only there inside the tunnel, whoever answers
    /// the others. Asking it shows whether the VPN works.
    public var inside: String?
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
        // A DNS server of the user's own at home is only reachable there. The VPN's own has an
        // address like those at home, but isn't one of them.
        let usual = identity.dns.isEmpty ? [DNSChoice.usualServer] : identity.dns
        var typed: [String] = []
        if settings.dns.isOverriding, case .typed(let server) = settings.dns.chosen { typed = server.addresses }
        let isHome = { (address: String) in
            settings.allowsLocalNetwork && typed.contains(address) && !usual.contains(address)
                && Self.ranges(Self.local).contains { $0.contains(address) }
        }
        // Without an IPv6 address in the tunnel, such lookups would go around it.
        let hasIPv6 = addresses.contains(where: \.isIPv6)
        let plan = settings.dns.plan(usual: identity.dns) { isHome($0) || hasIPv6 || !$0.contains(":") }
        (dns, dnsKind) = (plan.addresses, plan.kind)
        inside = (settings.dns.isOverriding ? usual : dns).first { IPRange($0)?.isIPv6 == false }
        // The most exact route wins. Mullvad's DNS and the loopback have addresses like those
        // at home, so they get routes of their own.
        included = Self.ranges(["0.0.0.0/0", "::/0"])
        for address in dns.filter({ !isHome($0) }) + [inside].compactMap(\.self) + (settings.mode.hasLoopback ? [Self.loopback] : []) {
            if let route = IPRange(address), !included.contains(route) { included.append(route) }
        }
        if settings.allowsLocalNetwork { excluded = Self.ranges(Self.local) }
    }

    private static func ranges(_ texts: [String]) -> [IPRange] { texts.compactMap(IPRange.init) }
}

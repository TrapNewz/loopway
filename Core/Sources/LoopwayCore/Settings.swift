import Foundation

public enum Mode: String, Codable, Sendable, CaseIterable {
    case vpnAndLoopback, vpnOnly, dnsAndLoopback, dnsOnly, loopbackOnly

    /// What happens to the internet.
    public enum Way: String, Sendable, CaseIterable {
        /// It goes through a server.
        case vpn
        /// Only the lookups go to a DNS server of the user's choice. Everything else stays as it is.
        case dns
        /// Nothing at all.
        case loopback
    }

    public init(_ way: Way, hasLoopback: Bool) {
        self = switch way {
        case .vpn: hasLoopback ? .vpnAndLoopback : .vpnOnly
        case .dns: hasLoopback ? .dnsAndLoopback : .dnsOnly
        case .loopback: .loopbackOnly
        }
    }

    public var way: Way {
        switch self {
        case .vpnAndLoopback, .vpnOnly: .vpn
        case .dnsAndLoopback, .dnsOnly: .dns
        case .loopbackOnly: .loopback
        }
    }

    public var hasVPN: Bool { way == .vpn }
    public var hasLoopback: Bool { self != .vpnOnly && self != .dnsOnly }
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
    public func servers(usual: [String]) -> [String] { plan(usual: usual.isEmpty ? [Self.usualServer] : usual).addresses }

    /// Who answers, and how. `reaches` says whether an address can be used at all. Without a valid
    /// one it's the VPN's own server: no DNS would mean no internet.
    func plan(usual: [String], hasFilters: Bool = true, reaches: (String) -> Bool = { _ in true }) -> DNSPlan {
        if isOverriding, var plan = chosen?.plan(way ?? .https) {
            plan.addresses = plan.addresses.filter(reaches)
            if !plan.addresses.isEmpty { return plan }
        }
        // Mullvad's filters are one address each: ads count 1, trackers 2, malware 4.
        // https://mullvad.net/en/blog/adding-another-layer-malware-dns-blocking
        let filter = (ads ? 1 : 0) + (trackers ? 2 : 0) + (malware ? 4 : 0)
        if filter > 0, hasFilters { return DNSPlan(addresses: ["100.64.0.\(filter)"]) }
        return DNSPlan(addresses: usual)
    }

    /// Without a VPN there is no other server to fall back to, so there always is one.
    public var alone: DNSServer { chosen ?? .known(.quad9) }

    /// The same for the tunnel, which asks by itself then: iOS can only be told addresses that don't
    /// change with every network. What the text means is written down in `Tunnel/dns`.
    var lookups: String {
        var plan = alone.plan(way ?? .https)
        if plan.addresses.isEmpty { plan = DNSServer.known(.quad9).plan(way ?? .https) }
        let kind: [String] = switch plan.kind {
        case .plain: ["kind=plain"]
        case .https(let url): ["kind=https", "place=\(url.absoluteString)"]
        case .tls(let host): ["kind=tls", "place=\(host)"]
        }
        return (kind + plan.addresses.map { "address=\($0)" }).joined(separator: "\n")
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
    /// the others. Asking it shows whether the VPN works. Nothing if there is none.
    public var inside: String?
    /// The same with an IPv6 address, for a VPN that has no other.
    public var insideIPv6: String?
    /// Whom to ask for what comes to `ownDNS`, and how. Nothing with a VPN or the loopback alone.
    public var lookups: String?
    /// What WireGuard carries. Whatever else iOS sends into the tunnel ends there.
    public var carried: [IPRange] = []
    /// The least that IPv6 allows, and with WireGuard's own 80 bytes still small enough for every
    /// network a phone gets into. More would be a little quicker at home and stand still elsewhere,
    /// so a larger number in a file doesn't count.
    public var mtu = Self.usualMTU

    static let usualMTU = 1280
    public static let loopback = "10.7.0.1"
    /// Who answers inside the tunnel when there is no VPN: Loopway itself. `Tunnel/dns` knows it too.
    public static let ownDNS = "10.7.0.53"
    /// What the phone is called when only the loopback runs.
    public static let ownAddress = "10.7.0.0"
    /// The same for IPv6, when the VPN has none. A made-up network that nobody else has.
    static let ownIPv6 = "fd6c:6f6f:7077:6179::1"
    /// Networks at home, and the ways devices there find each other.
    static let local = [
        "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32",
        "fe80::/10", "fc00::/7", "ff00::/8",
    ]

    public init(settings: TunnelSettings, identity: Identity?) {
        guard settings.mode.hasVPN, var identity else {
            // Nothing but these goes into the tunnel. For the loopback alone no DNS either, or
            // lookups would end here.
            addresses = Self.ranges(["\(Self.ownAddress)/32"])
            if settings.mode.way == .dns {
                (dns, inside, lookups) = ([Self.ownDNS], Self.ownDNS, settings.dns.lookups)
                included = Self.ranges(["\(Self.ownDNS)/32"])
            }
            if settings.mode.hasLoopback { included += Self.ranges(["\(Self.loopback)/32"]) }
            return
        }
        // An OpenVPN server hasn't answered yet, and only it knows the addresses. Until then what
        // wants out waits in the tunnel, instead of going around it.
        if identity.openVPN != nil, identity.addresses.isEmpty { identity.addresses = ["\(Self.ownAddress)/32"] }
        let hasLoopback = settings.mode.hasLoopback
        let own = identity.addresses.compactMap(IPRange.init)
        let (hasIPv4, hasIPv6) = (own.contains { !$0.isIPv6 }, own.contains(where: \.isIPv6))
        let speaks = { (address: String) in address.contains(":") ? hasIPv6 : hasIPv4 }
        let networks = identity.networks
        let isWhole = identity.takesInternet

        // If everything has to go through the VPN and it can only do one kind, the other one
        // would go around it. So that comes into the tunnel as well, and ends there. The
        // loopback needs IPv4 in any case.
        addresses = own
        if isWhole, !hasIPv6 { addresses += Self.ranges(["\(Self.ownIPv6)/128"]) }
        if isWhole || hasLoopback, !hasIPv4 { addresses += Self.ranges(["\(Self.ownAddress)/32"]) }
        carried = networks.filter { $0.isIPv6 ? hasIPv6 : hasIPv4 }

        if isWhole {
            let (four, six) = (networks.filter { !$0.isIPv6 }, networks.filter(\.isIPv6))
            // Unless the file leaves something out on purpose.
            included = four.isEmpty ? Self.ranges(["0.0.0.0/0"]) : four
            included += IPRange.share(six) > IPRange.publicIPv6 ? six : Self.ranges(["::/0"])
            if settings.allowsLocalNetwork { excluded = Self.ranges(Self.local) }
        } else {
            included = carried
            // Everything of one kind, and a few networks of the other.
            if settings.allowsLocalNetwork, IPRange.share(networks.filter(\.isIPv6)) >= IPRange.publicIPv6 {
                excluded = Self.ranges(Self.local).filter(\.isIPv6)
            }
        }
        excluded += IPRange.merged((identity.excluded ?? []).compactMap(IPRange.init)).filter { !included.contains($0) && !excluded.contains($0) }
        let isIn = { (address: String, networks: [IPRange]) in networks.contains { $0.contains(address) } }
        // `10.8.0.2/24` also says who else is there. The most exact route wins, so it comes back in.
        let around = IPRange.merged(own.filter { $0.length < ($0.isIPv6 ? 128 : 32) })
        for network in around where isIn(network.address, excluded) && !included.contains(network) { included.append(network) }

        // Who answers in the VPN. With the loopback on, its address is the phone itself.
        var usual = identity.dns.filter { IPRange($0) != nil && !$0.contains("/") && !(hasLoopback && $0 == Self.loopback) }
        if isWhole {
            usual = usual.filter(speaks)
            // Without any there would be no internet. The phone's usual one may stand in the
            // network around the VPN, and would hear every name.
            if usual.isEmpty, identity.hasFilters { usual = [DNSChoice.usualServer].filter(speaks) }
            if usual.isEmpty { usual = KnownDNS.quad9.addresses.filter(speaks) }
        }
        // A DNS server of the user's own at home is only reachable there. The VPN's own has an
        // address like those at home, but isn't one of them, and neither are its neighbours.
        var typed: [String] = []
        if settings.dns.isOverriding, case .typed(let server) = settings.dns.chosen { typed = server.addresses }
        let isHome = { (address: String) in
            settings.allowsLocalNetwork && typed.contains(address) && !usual.contains(address) && !isIn(address, around) && isIn(address, Self.ranges(Self.local))
        }
        // Without an address of that kind in the tunnel, such lookups would go nowhere.
        let plan = settings.dns.plan(usual: usual, hasFilters: identity.hasFilters && hasIPv4) { !isWhole || isHome($0) || speaks($0) }
        (dns, dnsKind) = (plan.addresses, plan.kind)
        // Not everything in the VPN: others are reached like the rest that isn't in the file.
        let there = isWhole ? (settings.dns.isOverriding ? usual : dns) : usual.filter { speaks($0) && isIn($0, carried + around) }
        inside = there.first { !$0.contains(":") }
        if inside == nil { insideIPv6 = there.first }

        // The most exact route wins. The VPN's DNS and the loopback have addresses like those
        // at home, so they get routes of their own.
        let needed = dns.filter { isWhole ? !isHome($0) : speaks($0) && usual.contains($0) && isIn($0, around) } + [inside ?? insideIPv6].compactMap(\.self)
        for address in needed {
            guard let route = IPRange(address) else { continue }
            if !isIn(address, carried) { carried.append(route) }
            if !included.contains(route), isWhole || !isIn(address, included) || isIn(address, excluded) { included.append(route) }
        }
        // A phone that is called like this itself needs no way there.
        if hasLoopback, !own.contains(where: { $0.address == Self.loopback }), let route = IPRange(Self.loopback), !included.contains(route) {
            included.append(route)
        }
        // Less than usual only where no IPv6 is needed: iOS switches that off below 1280.
        if let mtu = identity.mtu, mtu < Self.usualMTU, !addresses.contains(where: \.isIPv6) { self.mtu = max(576, mtu) }
    }

    private static func ranges(_ texts: [String]) -> [IPRange] { texts.compactMap(IPRange.init) }
}

extension Identity {
    /// What is behind the server, as few networks as possible. A file that says nothing, or
    /// nothing that can be read, means everything.
    var networks: [IPRange] {
        let listed = IPRange.merged((allowed ?? []).compactMap(IPRange.init))
        return listed.isEmpty ? ["0.0.0.0/0", "::/0"].compactMap(IPRange.init) : listed
    }

    /// Whether this is a way into the internet, and not only into some networks, like the one at
    /// home. Files that leave out a few networks still count, and so do halves like
    /// `0.0.0.0/1, 128.0.0.0/1`.
    public var takesInternet: Bool {
        guard let allowed else { return true }
        // Only a file for OpenVPN that wants nothing but what its server names, which isn't known yet.
        if allowed.isEmpty, openVPN != nil { return false }
        let networks = networks
        let four = networks.filter { !$0.isIPv6 }
        return IPRange.share(four) > 0.5 || four.isEmpty && IPRange.share(networks) >= IPRange.publicIPv6
    }

    /// Whether the DNS filters are there: addresses that only one provider has. Asked elsewhere,
    /// nobody would answer.
    public var hasFilters: Bool {
        let (filters, own) = (IPRange("100.64.0.0/24")!, IPRange("fc00:bbbb::/32")!)
        return dns.contains { $0 == DNSChoice.usualServer || filters.contains($0) } || addresses.compactMap(IPRange.init).contains { own.contains($0.address) }
    }
}

extension IPRange {
    /// `2000::/3` of all of IPv6: every address of the internet is in there.
    static let publicIPv6 = 0.125

    private struct Network: Hashable {
        var bytes: [UInt8]
        var length: Int

        /// Only the first bits count.
        func cut(to length: Int) -> Network {
            let bytes = bytes.enumerated().map { place, byte in
                let bits = min(8, max(0, length - place * 8))
                return bits == 0 ? 0 : byte & UInt8(truncatingIfNeeded: 0xFF00 >> bits)
            }
            return Network(bytes: bytes, length: length)
        }

        /// The other half of the network that is twice as large.
        var sibling: Network {
            var other = self
            other.bytes[(length - 1) / 8] ^= 0x80 >> UInt8((length - 1) % 8)
            return other
        }
    }

    /// The same addresses in as few networks as possible, IPv4 first. Files split them up in many
    /// ways, and iOS wants the first address of each.
    static func merged(_ ranges: [IPRange]) -> [IPRange] {
        [false, true].flatMap { isIPv6 -> [IPRange] in
            let size = isIPv6 ? 16 : 4
            var left: Set<Network> = []
            for range in ranges where range.isIPv6 == isIPv6 {
                var bytes = [UInt8](repeating: 0, count: size)
                guard inet_pton(isIPv6 ? AF_INET6 : AF_INET, range.address, &bytes) == 1 else { continue }
                left.insert(Network(bytes: bytes, length: range.length).cut(to: range.length))
            }
            let lengths = Set(left.map(\.length))
            left = left.filter { network in !lengths.contains { $0 < network.length && left.contains(network.cut(to: $0)) } }
            for length in stride(from: size * 8, to: 0, by: -1) {
                for network in left.filter({ $0.length == length }) where left.contains(network) && left.contains(network.sibling) {
                    left.remove(network)
                    left.remove(network.sibling)
                    left.insert(network.cut(to: length - 1))
                }
            }
            return left.sorted { $0.bytes.lexicographicallyPrecedes($1.bytes) }.compactMap { network in
                var text = [CChar](repeating: 0, count: 64)
                let shown = text.withUnsafeMutableBufferPointer {
                    inet_ntop(isIPv6 ? AF_INET6 : AF_INET, network.bytes, $0.baseAddress!, 64).map { String(cString: $0) }
                }
                return shown.flatMap { IPRange("\($0)/\(network.length)") }
            }
        }
    }

    /// How much of all addresses of its kind these are, 1 for everything. For merged networks.
    static func share(_ networks: [IPRange]) -> Double { networks.reduce(0) { $0 + pow(0.5, Double($1.length)) } }
}

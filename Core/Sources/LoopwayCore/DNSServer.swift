import Foundation

/// Public DNS services that can be picked with a tap.
public enum KnownDNS: String, Codable, CaseIterable, Sendable {
    case cloudflare, quad9, adguard, google

    /// As they write it themselves.
    public var name: String {
        switch self {
        case .cloudflare: "Cloudflare"
        case .quad9: "Quad9"
        case .adguard: "AdGuard"
        case .google: "Google"
        }
    }

    // From their own pages, read on 31 December 2026:
    // https://developers.cloudflare.com/1.1.1.1/encryption/
    // https://quad9.net/service/service-addresses-and-features/
    // https://adguard-dns.io/kb/general/dns-providers/
    // https://developers.google.com/speed/public-dns/docs/secure-transports

    /// IPv4 first. The same ones answer encrypted and plain.
    public var addresses: [String] {
        switch self {
        case .cloudflare: ["1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"]
        case .quad9: ["9.9.9.9", "149.112.112.112", "2620:fe::fe", "2620:fe::9"]
        case .adguard: ["94.140.14.14", "94.140.15.15", "2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff"]
        case .google: ["8.8.8.8", "8.8.4.4", "2001:4860:4860::8888", "2001:4860:4860::8844"]
        }
    }

    /// For DNS over HTTPS.
    public var url: URL {
        switch self {
        case .cloudflare: URL(string: "https://cloudflare-dns.com/dns-query")!
        case .quad9: URL(string: "https://dns.quad9.net/dns-query")!
        case .adguard: URL(string: "https://dns.adguard-dns.com/dns-query")!
        case .google: URL(string: "https://dns.google/dns-query")!
        }
    }

    /// For DNS over TLS.
    public var host: String {
        switch self {
        case .cloudflare: "one.one.one.one"
        case .quad9: "dns.quad9.net"
        case .adguard: "dns.adguard-dns.com"
        case .google: "dns.google"
        }
    }
}

/// How lookups travel. Plain ones can be read and redirected by the VPN provider.
public enum DNSWay: String, Codable, CaseIterable, Sendable { case https, tls }

/// A server the user typed: `9.9.9.9`, `https://dns.example/dns-query` or `tls://dns.example`.
public struct TypedDNS: Hashable, Codable, Sendable {
    public enum Kind: Hashable, Codable, Sendable {
        case plain
        case https(URL)
        case tls(host: String)
    }

    public var kind: Kind
    /// The IP addresses. For the encrypted kinds the app looks them up before it saves: inside the
    /// tunnel nobody could answer that question yet.
    public var addresses: [String]

    public init(kind: Kind, addresses: [String]) { (self.kind, self.addresses) = (kind, addresses) }
}

/// Who answers lookups instead of the server in the VPN file.
public enum DNSServer: Hashable, Codable, Sendable {
    case nextDNS(NextDNS.Resolver)
    case known(KnownDNS)
    case typed(TypedDNS)

    public var name: String {
        switch self {
        case .nextDNS: "NextDNS"
        case .known(let known): known.name
        case .typed(let typed): typed.text
        }
    }

    /// Its addresses, and the way to them.
    func plan(_ way: DNSWay) -> DNSPlan {
        switch self {
        case .nextDNS(let resolver):
            DNSPlan(addresses: NextDNS.Resolver.addresses, kind: way == .https ? .https(resolver.url) : .tls(host: resolver.host))
        case .known(let known):
            DNSPlan(addresses: known.addresses, kind: way == .https ? .https(known.url) : .tls(host: known.host))
        case .typed(let typed):
            DNSPlan(addresses: typed.isWhole ? typed.addresses.filter { IPRange($0) != nil && !$0.contains("/") } : [], kind: typed.kind)
        }
    }
}

/// What a choice comes down to.
struct DNSPlan: Equatable {
    var addresses: [String]
    var kind = TypedDNS.Kind.plain
}

// MARK: Reading what was typed

extension TypedDNS {
    /// Up to four addresses, `https://…`, or `tls://…`, which may also be only the name. Nothing if
    /// it is anything else. Without addresses, `host` has to be looked up before it can be used.
    public static func read(_ text: String) -> TypedDNS? {
        let parts = text.split(whereSeparator: { $0.isWhitespace || ",;".contains($0) }).map(String.init)
        guard let first = parts.first, text.utf8.count <= 500 else { return nil }
        if parts.allSatisfy(isUsable) {
            let addresses = parts.enumerated().filter { parts.firstIndex(of: $1) == $0 }.map(\.element)
            return addresses.count <= 4 ? TypedDNS(kind: .plain, addresses: addresses) : nil
        }
        guard parts.count == 1 else { return nil }
        let pieces = first.split(separator: "/", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        switch (pieces[0].lowercased(), pieces.count) {
        case ("https:", 3...) where pieces[1].isEmpty: return https(pieces[2], pieces.count == 4 ? "/" + pieces[3] : "")
        case ("tls:", 3...) where pieces[1].isEmpty && (pieces.count == 3 || pieces[3].isEmpty): return tls(pieces[2])
        case (_, 1): return tls(first)
        default: return nil
        }
    }

    private static func https(_ place: String, _ path: String) -> TypedDNS? {
        // The standard writes `{?dns}` where the question goes. iOS adds that by itself.
        let path = path.hasSuffix("{?dns}") ? String(path.dropLast(6)) : path
        guard path.wholeMatch(of: #/(?:[A-Za-z0-9\-._~\/!$&'()*+,;=:@]|%[0-9A-Fa-f]{2})*/#) != nil else { return nil }
        let (address, port): (String?, String?)
        let shown: String
        if let match = place.wholeMatch(of: #/\[([0-9A-Fa-f:.]+)\](?::([0-9]{1,5}))?/#) {
            (address, port) = (String(match.1), match.2.map(String.init))
            shown = "[\(match.1)]"
        } else if let match = place.wholeMatch(of: #/([^:]+)(?::([0-9]{1,5}))?/#) {
            let host = String(match.1)
            address = IPRange(host) != nil ? host : nil
            guard let name = address ?? name(host) else { return nil }
            (shown, port) = (name, match.2.map(String.init))
        } else {
            return nil
        }
        if let address, !isUsable(address) { return nil }
        if let port { guard let number = Int(port), (1...65_535).contains(number) else { return nil } }
        let end = port == nil || port == "443" ? "" : ":\(port!)"
        guard let url = URL(string: "https://\(shown)\(end)\(path)") else { return nil }
        return TypedDNS(kind: .https(url), addresses: address.map { [$0] } ?? [])
    }

    /// iOS always uses the usual port here, and wants a name to check the certificate with.
    private static func tls(_ place: String) -> TypedDNS? {
        name(place.hasSuffix(":853") ? String(place.dropLast(4)) : place).map { TypedDNS(kind: .tls(host: $0), addresses: []) }
    }

    /// A full name, like `dns.example`, in small letters.
    static func name(_ text: String) -> String? {
        let name = (text.hasSuffix(".") ? String(text.dropLast()) : text).lowercased()
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard name.utf8.count <= 253, labels.count > 1, labels.last?.allSatisfy(\.isNumber) == false,
            labels.allSatisfy({ $0.utf8.count <= 63 && $0.wholeMatch(of: #/[a-z0-9](?:[a-z0-9\-]*[a-z0-9])?/#) != nil })
        else { return nil }
        return name
    }

    /// Whether a DNS server can be there at all: not the phone itself, a group or nobody.
    public static func isUsable(_ address: String) -> Bool {
        guard IPRange(address) != nil, !address.contains(where: { "/%".contains($0) }) else { return false }
        return !nowhere.contains { $0.contains(address) }
    }

    private static let nowhere = [
        "0.0.0.0/8", "127.0.0.0/8", "224.0.0.0/3", "\(NetworkPlan.loopback)/32", "\(NetworkPlan.ownDNS)/32", "\(NetworkPlan.ownAddress)/32", "::/127", "ff00::/8", "fe80::/10",
        // IPv4 written as IPv6. The second kind is made up by mobile networks and only works there.
        "::ffff:0:0/96", "64:ff9b::/96",
    ].compactMap(IPRange.init)

    /// The name whose addresses have to be known.
    public var host: String? {
        switch kind {
        case .plain: return nil
        case .tls(let host): return host
        case .https(let url):
            guard let host = url.host(), IPRange(host.trimmingCharacters(in: ["[", "]"])) == nil else { return nil }
            return host
        }
    }

    /// The same server with the addresses that a lookup of `host` brought, or nothing if none of
    /// them can be one. Up to two of each kind.
    public func found(_ all: [String]) -> TypedDNS? {
        let usable = all.enumerated().filter { all.firstIndex(of: $1) == $0 && Self.isUsable($1) }.map(\.element)
        let addresses = usable.filter { !$0.contains(":") }.prefix(2) + usable.filter { $0.contains(":") }.prefix(2)
        return addresses.isEmpty ? nil : TypedDNS(kind: kind, addresses: Array(addresses))
    }

    /// As one would type it.
    public var text: String {
        switch kind {
        case .plain: addresses.joined(separator: ", ")
        case .https(let url): url.absoluteString
        case .tls(let host): "tls://\(host)"
        }
    }

    /// Saved settings could hold anything.
    fileprivate var isWhole: Bool {
        switch kind {
        case .plain: true
        case .https(let url): url.scheme == "https" && url.host()?.isEmpty == false
        case .tls(let host): !host.isEmpty
        }
    }
}

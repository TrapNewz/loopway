import Foundation

/// Takes the WireGuard servers out of a profile of a rule-based proxy app, and counts the rest.
/// What a profile can hold: https://wiki.metacubex.one/en/config/
/// Nothing in it is ever loaded from the internet or run.
enum ConfigurationReader {
    struct Result: Sendable {
        var servers: [(server: Server, identity: Identity)] = []
        var left: [Import.Left] = []
        /// It brings the traffic for our loopback address back to the phone.
        var asksForLoopback = false
    }

    /// Real ones have tens of thousands of rules, which are a few megabytes.
    static let mostBytes = 8 << 20
    private static let mostServers = 5000

    static func read(_ text: String) throws(Import.Problem) -> Result {
        guard text.utf8.count <= mostBytes else { throw .tooLarge }
        let all: YAML
        do { all = try YAML.read(text) } catch { throw .damaged }

        var result = Result()
        var counts = Counts()
        var downloads = 0
        // A provider is a list of servers, mostly one on the internet. Some have theirs with them.
        var proxies = (all["proxies"] ?? all["Proxy"])?.list ?? []
        for provider in (all["proxy-providers"]?.map ?? [:]).sorted(by: { $0.key < $1.key }).map(\.value) {
            if provider["type"]?.text?.lowercased() != "inline" { downloads += 1 }
            proxies += provider["payload"]?.list ?? []
            // The same long list again and again.
            guard proxies.count <= mostBytes / 8 else { throw .tooLarge }
        }
        let common = DNS(all)
        var usesCommon = false
        var seen = 0
        for proxy in proxies {
            guard let type = proxy["type"]?.text?.trimmingCharacters(in: .whitespaces).lowercased() else {
                // Whatever it is, it was meant to be a server.
                if !proxy.isEmpty { counts.add(.servers("?"), name(proxy)) }
                continue
            }
            guard type == "wireguard" else {
                // These are no servers, only names for "directly" and "not at all".
                if !["direct", "reject", "dns", "pass", "rematch"].contains(type) { counts.add(.servers(word(type)), name(proxy)) }
                continue
            }
            seen += 1
            guard seen <= mostServers else { throw .tooLarge }
            switch read(proxy) {
            case .success(var found):
                if found.identity.dns.isEmpty, found.server.place != nil, !common.addresses.isEmpty {
                    found.identity.dns = common.addresses
                    usesCommon = true
                }
                result.servers.append(found)
            case .failure(.special): counts.add(.special, name(proxy))
            case .failure(.broken(let problem)): counts.add(.file(problem), name(proxy))
            }
        }

        // One that only says "everything else" changes nothing.
        let isRule = { (rule: YAML) in rule.text.map { !$0.prefix(6).uppercased().hasPrefix("MATCH,") && !isAboutHome($0) } ?? false }
        var rules = (all["rules"] ?? all["Rule"])?.list.count(where: isRule) ?? 0
        for list in (all["sub-rules"]?.map ?? [:]).values.prefix(1000) { rules += list.list.count }
        // A list of rules in a file of its own.
        if all["proxies"] == nil { rules += all["payload"]?.list.count ?? 0 }
        counts.add(.rules, count: rules)
        counts.add(.groups, count: (all["proxy-groups"] ?? all["Proxy Group"])?.list.count ?? 0)
        let addresses = loopbacks(all["tun"])
        result.asksForLoopback = addresses.contains(NetworkPlan.loopback)
        counts.add(.loopbacks, count: addresses.count { $0 != NetworkPlan.loopback })
        counts.add(.downloads, count: downloads + (all["rule-providers"]?.map.count ?? 0))
        if common.isMore || (common.isSet && !usesCommon) { counts.add(.dns, count: 1) }
        result.left = counts.all
        return result
    }

    /// Devices at home are reached directly here as well.
    private static func isAboutHome(_ rule: String) -> Bool {
        let parts = rule.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
        guard parts.count >= 3, parts[2] == "DIRECT" else { return false }
        switch parts[0] {
        case "GEOIP": return ["LAN", "PRIVATE"].contains(parts[1])
        case "IP-CIDR", "IP-CIDR6":
            guard let range = IPRange(parts[1]) else { return false }
            return (NetworkPlan.local + ["127.0.0.0/8", "::1/128"]).compactMap(IPRange.init).contains { $0.isIPv6 == range.isIPv6 && $0.length <= range.length && $0.contains(range.address) }
        default: return false
        }
    }

    /// Addresses whose traffic comes back to the phone, each once. Turned off, they mean nothing.
    private static func loopbacks(_ tun: YAML?) -> Set<String> {
        guard let tun, !["false", "off", "no"].contains(tun["enable"]?.text?.lowercased()) else { return [] }
        return Set(strings(get(tun, "loopback-address")).map { text in
            // `10.7.0.1/32` is the same.
            IPRange(text).map { $0.length == ($0.isIPv6 ? 128 : 32) ? $0.address : text } ?? text
        })
    }

    /// The links of a subscription, as if each was a server in a profile.
    static func left(_ links: [String: Int]) -> [Import.Left] {
        var counts = Counts()
        for (word, count) in links.sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }) {
            switch word {
            // An address where a list can be loaded.
            case "http", "https", "sub": counts.add(.downloads, count: count)
            case _ where word.hasPrefix("clash") || word.hasPrefix("mihomo"): counts.add(.downloads, count: count)
            // Nobody has written down what is in such a link.
            case "wireguard", "wg": counts.add(.special, count: count)
            default: counts.add(.servers(Self.word(word)), count: count)
            }
        }
        return counts.all
    }

    // MARK: One server

    private enum Refusal: Error {
        case special
        case broken(ConfReader.Problem)
    }

    private static func read(_ proxy: YAML) -> Swift.Result<(server: Server, identity: Identity), Refusal> {
        do throws(Refusal) { return .success(try server(proxy)) } catch { return .failure(error) }
    }

    private static func server(_ proxy: YAML) throws(Refusal) -> (server: Server, identity: Identity) {
        // Changed WireGuard, or a way through another server.
        for key in ["amnezia-wg-option", "dialer-proxy"] where get(proxy, key)?.isEmpty == false { throw .special }
        // With `peers`, those say where the server is, and what stands beside them doesn't count.
        var peer = proxy
        let peers = get(proxy, "peers")?.list ?? []
        if !peers.isEmpty {
            // Several at once, each for other addresses. Here one server gets everything.
            guard peers.count == 1 else { throw .special }
            peer = peers[0]
        }
        guard isPlain(get(peer, "reserved")) else { throw .special }

        guard let secret = get(proxy, "private-key")?.text else { throw .broken(.noKey) }
        guard let key = SecretKey(base64: secret) else { throw .broken(.badKey) }
        var addresses: [String] = []
        for text in [get(proxy, "ip"), get(proxy, "ipv6")].compactMap({ $0?.text }) {
            for part in text.split(separator: ",").prefix(8) {
                guard let range = IPRange(part.trimmingCharacters(in: .whitespaces)), TypedDNS.isUsable(range.address) else { throw .broken(.badAddress) }
                addresses.append("\(range.address)/\(range.length)")
            }
        }
        guard !addresses.isEmpty else { throw .broken(.noAddress) }

        guard let publicKey = get(peer, "public-key")?.text, let place = get(peer, "server")?.text else { throw .broken(.noServer) }
        guard let normal = SecretKey(base64: publicKey)?.base64, let host = host(place),
            let port = get(peer, "port")?.text.flatMap({ UInt16($0) }), port > 0
        else { throw .broken(.badServer) }
        var shared: SecretKey?
        if let text = (get(peer, "pre-shared-key") ?? get(peer, "preshared-key"))?.text, !text.isEmpty {
            shared = SecretKey(base64: text)
            // Only zeros mean that there is none.
            guard shared != nil || Data(base64Encoded: text) == Data(count: 32) else { throw .broken(.badKey) }
        }

        var allowed: [String]?
        let networks = strings(get(peer, "allowed-ips"))
        if !networks.isEmpty {
            let ranges = networks.count <= 256 ? networks.compactMap(IPRange.init) : []
            guard ranges.count == networks.count else { throw .broken(.badAddress) }
            if isEverything(ranges) {
                // Such a server throws IPv6 away, so the phone shouldn't have any. Without `peers`,
                // proxy apps don't look at the list at all.
                if !peers.isEmpty, !ranges.contains(where: \.isIPv6), addresses.contains(where: { !$0.contains(":") }) { addresses.removeAll { $0.contains(":") } }
            } else {
                allowed = ranges.map { "\($0.address)/\($0.length)" }
            }
        }
        // Only a small one says something about the way. The big ones are what everybody writes.
        let size = get(proxy, "mtu")?.text.flatMap { Int($0) }.flatMap { (576..<1280).contains($0) ? $0 : nil }
        let own = strings(get(proxy, "dns")).prefix(16).flatMap(DNS.plain)
        let identity = Identity(key: key, addresses: addresses, dns: DNS.few(own), presharedKey: shared, mtu: size, allowed: allowed)
        return (named(name(proxy), normal, host, port), identity)
    }

    private static func named(_ name: String?, _ publicKey: String, _ host: String, _ port: UInt16) -> Server {
        let name = name ?? host
        // Most names don't have this in them, and the exact look takes a while.
        if name.lowercased().contains("-wg-"), let id = ConfReader.serverName(in: name), Places.country(String(id.prefix(2))) != nil {
            return Server(id: id, publicKey: publicKey, host: host, port: port, name: id == name.lowercased() ? nil : name)
        }
        let id = PlaceReader.id(name: name, publicKey: publicKey, host: host, port: port)
        return Server(id: id, publicKey: publicKey, host: host, port: port, place: PlaceReader.place(in: name, host: host) ?? Server.unknownPlace, name: name)
    }

    /// Apps take `private_key` as well.
    private static func get(_ map: YAML, _ key: String) -> YAML? { map[key] ?? map[key.replacing("-", with: "_")] }

    private static func strings(_ value: YAML?) -> [String] {
        if let text = value?.text { return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        // Longer ones are refused by whoever asks, so there is no need to read them.
        return value?.list.prefix(1000).compactMap(\.text) ?? []
    }

    /// Three bytes that some services want in every packet. Zeros are what WireGuard sends anyway.
    private static func isPlain(_ reserved: YAML?) -> Bool {
        guard let reserved, !reserved.isEmpty else { return true }
        if let text = reserved.text { return Data(base64Encoded: text)?.allSatisfy { $0 == 0 } ?? false }
        return reserved.list.count <= 3 && reserved.list.allSatisfy { $0.text.flatMap { Int($0) } == 0 }
    }

    private static func isEverything(_ ranges: [IPRange]) -> Bool {
        let all = Set(ranges.map { "\($0.address)/\($0.length)" })
        return all.contains("0.0.0.0/0") || all.isSuperset(of: ["0.0.0.0/1", "128.0.0.0/1"])
    }

    /// An address, or a name that can be looked up. Some lists hold a line like "ends in May" as a
    /// server at `0.0.0.0`.
    private static func host(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: ["[", "]", " "])
        if let range = IPRange(text) { return TypedDNS.isUsable(text) ? range.address : nil }
        return ConfReader.host(text)
    }

    private static func name(_ proxy: YAML) -> String? {
        let clean = proxy["name"]?.text?.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || $0 == "\u{200D}" } ?? .init()
        let name = String(String.UnicodeScalarView(clean)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty || SecretKey.mayBe(in: name) ? nil : String(name.prefix(100))
    }

    /// The word for a kind, as it may be shown. A longer one is something else, maybe even a key.
    private static func word(_ text: String) -> String {
        let clean = text.utf8.count <= 24 && text.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x7A).contains($0) || $0 == UInt8(ascii: "-") }
        return clean && !text.isEmpty ? text : "?"
    }

    // MARK: DNS

    /// What the file says about DNS for everything. Its first servers are used where a server brings
    /// none of its own. The rest, like other DNS for some websites, has no place here.
    private struct DNS {
        var addresses: [String] = []
        var isSet = false
        var isMore = false

        init(_ all: YAML) {
            if all["hosts"]?.isEmpty == false { isMore = true }
            guard let dns = all["dns"], !["false", "off", "no"].contains(dns["enable"]?.text?.lowercased()) else { return }
            let servers = strings(dns["nameserver"])
            isSet = !servers.isEmpty
            // One at home isn't there behind the VPN.
            let usable = servers.prefix(16).map { Self.plain($0).filter { address in !NetworkPlan.local.compactMap(IPRange.init).contains { $0.contains(address) } } }
            addresses = Self.few(usable.flatMap(\.self))
            if usable.contains(where: \.isEmpty) || ["fallback", "nameserver-policy"].contains(where: { dns[$0]?.isEmpty == false }) { isMore = true }
        }

        static func few(_ all: some Sequence<String>) -> [String] {
            var seen: Set<String> = []
            return Array(all.filter { seen.insert($0).inserted }.prefix(4))
        }

        /// Addresses that answer plain lookups: `1.1.1.1`, `udp://1.1.1.1:53`, or an encrypted one of
        /// a service whose plain addresses are known. Inside the tunnel they are encrypted as well.
        static func plain(_ text: String) -> [String] {
            var text = text.prefix { $0 != "#" }.lowercased()
            var way = "udp"
            if let range = text.range(of: "://") { (way, text) = (String(text[..<range.lowerBound]), String(text[range.upperBound...])) }
            var host = String(text.prefix { $0 != "/" && $0 != "?" })
            if host.hasPrefix("["), let end = host.firstIndex(of: "]") {
                host = String(host[host.index(after: host.startIndex)..<end])
            } else if host.count(where: { $0 == ":" }) == 1, let colon = host.firstIndex(of: ":") {
                if way == "udp" || way == "tcp", host[colon...] != ":53" { return [] }
                host = String(host[..<colon])
            }
            if way == "udp" || way == "tcp" { return TypedDNS.isUsable(host) ? [host] : [] }
            let known = KnownDNS.allCases.first { $0.host == host || $0.url.host() == host || $0.addresses.contains(host) }
            return known.map { Array($0.addresses.prefix(2)) } ?? []
        }
    }

    // MARK: Counting

    /// One line for each kind, in the order they were found.
    private struct Counts {
        private(set) var all: [Import.Left] = []
        private var places: [Import.Left.Kind: Int] = [:]

        mutating func add(_ kind: Import.Left.Kind, _ name: String? = nil, count: Int = 1) {
            guard count > 0 else { return }
            if let place = places[kind] {
                all[place].count += count
            } else if case .servers(let word) = kind, word != "?", places.count >= 30 {
                // Nobody has that many kinds. The rest goes together.
                add(.servers("?"), count: count)
            } else {
                places[kind] = all.count
                all.append(Import.Left(kind, count: count, name: name))
            }
        }
    }
}

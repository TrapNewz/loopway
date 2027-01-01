import Foundation

/// Reads one WireGuard file, whoever made it.
public enum ConfReader {
    public enum Problem: Error, Equatable, Sendable {
        case notText, noKey, badKey, noAddress, badAddress, noServer, badServer
        /// More than one, each for a part of the traffic. Leaving one out would change what the file is for.
        case severalServers
        /// Made for a changed WireGuard that hides itself. Its server doesn't answer the real one.
        case special
        /// It names other files with its keys, and those didn't come along.
        case missing
    }

    public struct Result: Equatable, Sendable {
        public var identity: Identity
        public var server: Server
    }

    public static func read(name: String, data: Data) throws -> Result {
        guard data.count <= 64 << 10, let text = text(of: data) else { throw Problem.notText }
        let file = File(text)

        guard let secret = file["interface", "privatekey"].first else { throw Problem.noKey }
        guard let key = SecretKey(base64: secret) else { throw Problem.badKey }
        let addresses = file["interface", "address"]
        guard !addresses.isEmpty else { throw Problem.noAddress }
        guard addresses.count <= 8, addresses.allSatisfy(isUsable) else { throw Problem.badAddress }
        guard !file.isSpecial else { throw Problem.special }

        guard file.peers <= 1 else { throw Problem.severalServers }
        guard file.peers == 1, let publicKey = file["peer", "publickey"].first, let endpoint = file["peer", "endpoint"].first
        else { throw Problem.noServer }
        guard let normal = SecretKey(base64: publicKey)?.base64, let (host, port) = split(endpoint) else {
            throw Problem.badServer
        }
        var identity = Identity(key: key, addresses: addresses, dns: servers(file["interface", "dns"]))
        identity.presharedKey = try sharedKey(file["peer", "presharedkey"].first)
        // Outside of that, it is a mistake, and iOS would refuse the whole tunnel.
        identity.mtu = file["interface", "mtu"].first.flatMap { Int($0) }.flatMap { (576...1500).contains($0) ? $0 : nil }
        identity.allowed = try networks(file["peer", "allowedips"])
        // Another app on this iPhone answers, as sideloading apps do for their loopback. That only
        // makes sense for a few networks: the internet isn't in there.
        guard !Server.isHere(host) || !identity.takesInternet else { throw Problem.badServer }

        if let id = serverName(in: name.split(separator: "/").last.map(String.init) ?? ""), Places.country(String(id.prefix(2))) != nil {
            return Result(identity: identity, server: Server(id: id, publicKey: normal, host: host, port: port))
        }
        let (title, names) = names(of: name, file, host)
        let server = Server(
            id: PlaceReader.id(name: title, publicKey: normal, host: host, port: port), publicKey: normal, host: host, port: port,
            place: PlaceReader.place(in: names, host: host) ?? Server.unknownPlace, name: title)
        return Result(identity: identity, server: server)
    }

    /// Mullvad's name anywhere in a file name: `ca-mtr-wg-301 (1).conf` counts too.
    public static func serverName(in file: String) -> String? {
        let name = file.lowercased()
        guard let match = name.firstMatch(of: #/(?:^|[^a-z0-9])([a-z]{2}-[a-z]{3}-wg-[0-9]{1,4})(?![0-9])/#) else { return nil }
        return String(match.1)
    }

    // MARK: The parts of a file

    /// What stands in a file. Whatever isn't known is left out, also `PostUp` and the like:
    /// nothing in a file is ever run.
    private struct File {
        private var fields: [String: [String]] = [:]
        var peers = 0
        /// `# Name = Toronto 3`
        var titles: [String] = []
        /// The first line below `[Peer]`, if it is a remark. Some write the server's name there.
        var remark: String?

        /// Keys may repeat (`Address` can stand on two lines), and a line may hold several values.
        subscript(section: String, key: String) -> [String] { fields["\(section) \(key)", default: []] }

        init(_ text: String) {
            var section = ""
            var isFirst = false
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.split(maxSplits: 1, omittingEmptySubsequences: false) { $0 == "#" || $0 == ";" }
                let line = parts[0].trimmingCharacters(in: .whitespaces)
                if line.isEmpty {
                    if parts.count == 2 { read(remark: parts[1].trimmingCharacters(in: .whitespaces), section, isFirst) }
                    continue
                }
                isFirst = false
                if line.hasPrefix("[") {
                    section = line.trimmingCharacters(in: CharacterSet(charactersIn: "[] \t")).lowercased()
                    if section == "peer" { (peers, isFirst) = (peers + 1, true) }
                    continue
                }
                guard let equals = line.firstIndex(of: "=") else { continue }
                let key = "\(section) \(line[..<equals].trimmingCharacters(in: .whitespaces).lowercased())"
                let values = line[line.index(after: equals)...].split(separator: ",")
                fields[key, default: []] += values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
        }

        private mutating func read(remark text: String, _ section: String, _ isFirst: Bool) {
            guard text.count <= 80 else { return }
            if let match = text.wholeMatch(of: #/(name|server|location|city|country|serveur|lieu|ville|pays)\s*[:=]\s*(\S.*)/#.ignoresCase()) {
                // Above, `Name` is what the phone is called.
                if match.1.lowercased() != "name" || section == "peer" { titles.append(String(match.2)) }
            } else if section == "peer", isFirst, remark == nil, !text.contains("="), !text.hasSuffix(".") {
                remark = text
            }
        }

        /// Other numbers than WireGuard's own in front of its messages. Without them, `Jc` and so
        /// on only send some nonsense first, and that can be left out.
        var isSpecial: Bool {
            (1...4).contains { number in
                self["interface", "s\(number)"].contains { $0 != "0" } || self["interface", "h\(number)"].contains { $0 != "\(number)" }
            }
        }
    }

    /// Windows also writes text with two bytes for each letter. A strange letter in a remark is no
    /// reason to refuse a file.
    private static func text(of data: Data) -> String? {
        let start = [UInt8](data.prefix(2))
        let isWide = start == [0xFF, 0xFE] || start == [0xFE, 0xFF]
        if isWide, !data.count.isMultiple(of: 2) { return nil }
        guard let text = isWide ? String(data: data, encoding: .utf16) : String(decoding: data, as: UTF8.self), !text.contains("\0") else { return nil }
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    private static func isUsable(_ address: String) -> Bool { IPRange(address).map { !$0.isNobody } ?? false }

    /// The addresses among them. Names there are for finding devices in the provider's network.
    private static func servers(_ dns: [String]) -> [String] {
        var servers: [String] = []
        for one in dns where !one.contains("/") && isUsable(one) && !servers.contains(one) { servers.append(one) }
        return Array(servers.prefix(4))
    }

    private static func sharedKey(_ text: String?) throws -> SecretKey? {
        guard let text else { return nil }
        // Only zeros mean that there is none.
        if let data = Data(base64Encoded: text), data.count == 32, data.allSatisfy({ $0 == 0 }) { return nil }
        guard let key = SecretKey(base64: text) else { throw Problem.badKey }
        return key
    }

    /// The networks behind the server, or nothing for the whole internet. Some write that in halves.
    private static func networks(_ texts: [String]) throws -> [String]? {
        guard !texts.isEmpty else { return nil }
        guard texts.count <= 1000 else { throw Problem.badAddress }
        var networks: [String] = []
        var known: Set<IPRange> = []
        for text in texts {
            guard let range = IPRange(text) else { throw Problem.badAddress }
            if known.insert(range).inserted { networks.append("\(range.address)/\(range.length)") }
        }
        let four = known.filter { !$0.isIPv6 }
        let isAll = four.contains { $0.length == 0 }
            || four.contains { $0.length == 1 && $0.contains("0.0.0.0") } && four.contains { $0.length == 1 && $0.contains("128.0.0.0") }
        return isAll ? nil : networks
    }

    // MARK: Names

    /// What people see, and everything that may say where the server is.
    private static func names(of path: String, _ file: File, _ host: String) -> (String, [String]) {
        names(of: path, titles: file.titles, remark: file.remark, host: host)
    }

    static func names(of path: String, titles all: [String], remark: String? = nil, host: String) -> (String, [String]) {
        let path = String(path.suffix(300))
        let last = path.split(separator: "/").last.map(String.init) ?? path
        var name = shown(last.replacing(#/(\.(conf|txt|config|ovpn))+$/#.ignoresCase(), with: "").replacing(#/\s*(\([0-9]+\)|\bcop(y|ie)( [0-9]+)?)$/#.ignoresCase(), with: ""))
        let remark = remark.map(shown) ?? ""
        let titles = all.map(shown).filter { !$0.isEmpty }
        // `wg0.conf` says nothing. What stands in the file may.
        if PlaceReader.isEmpty(name) { name = "" }
        let title = [titles.first ?? "", name, remark, host].first { !$0.isEmpty } ?? host
        return (title, titles + [name, remark, path].filter { !$0.isEmpty })
    }

    /// Without what can't be seen or turns the text around, and not longer than a line.
    private static func shown(_ text: String) -> String {
        let scalars = text.replacing("_", with: " ").unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .privateUse, .unassigned, .surrogate, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        // Someone may have kept an old key in a remark.
        guard !SecretKey.mayBe(in: text) else { return "" }
        let text = String(String.UnicodeScalarView(scalars)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(text.prefix(60)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Where the server listens

    /// `1.2.3.4:51820`, `[2001:db8::1]:51820` or `nl1.example.com:51820`.
    private static func split(_ endpoint: String) -> (String, UInt16)? {
        guard let colon = endpoint.lastIndex(of: ":"), let port = UInt16(endpoint[endpoint.index(after: colon)...]), port > 0
        else { return nil }
        var host = String(endpoint[..<colon])
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
            guard host.contains(":") else { return nil }
        } else if host.contains(":") {
            return nil
        }
        guard !host.contains("/") else { return nil }
        if let range = IPRange(host) { return range.isNobody && !Server.isHere(host) ? nil : (host, port) }
        return Self.host(host).map { ($0, port) }
    }

    /// A name that can be looked up, in small letters. One without a dot is only known at home.
    public static func host(_ text: String) -> String? {
        let name = text.lowercased()
        let parts = (name.hasSuffix(".") ? name.dropLast() : name[...]).split(separator: ".", omittingEmptySubsequences: false)
        guard name.utf8.count <= 253, parts.count > 1, parts.last?.contains(where: { !$0.isNumber }) == true,
            parts.allSatisfy({ part in
                (1...63).contains(part.count) && part.first != "-" && part.last != "-"
                    && part.utf8.allSatisfy { (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D || $0 == 0x5F }
            })
        else { return nil }
        return parts.joined(separator: ".")
    }
}

/// An IP address, with the length of its network if it has one.
public struct IPRange: Hashable, Sendable {
    public var address: String
    public var length: Int
    public var isIPv6: Bool

    public init?(_ text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first, parts.count <= 2 else { return nil }
        var (four, six) = (in_addr(), in6_addr())
        if inet_pton(AF_INET, first, &four) == 1 {
            isIPv6 = false
        } else if inet_pton(AF_INET6, first, &six) == 1 {
            isIPv6 = true
        } else {
            return nil
        }
        address = first
        length = isIPv6 ? 128 : 32
        if parts.count == 2 {
            guard let number = Int(parts[1]), parts[1].allSatisfy(\.isNumber), (0...length).contains(number) else { return nil }
            length = number
        }
    }

    /// Whether an address lies in this network.
    public func contains(_ other: String) -> Bool {
        guard let mine = Self.bytes(address), let theirs = Self.bytes(other), mine.count == theirs.count else { return false }
        return zip(mine, theirs).enumerated().allSatisfy { place, pair in
            let bits = min(8, max(0, length - place * 8))
            let mask = bits == 0 ? 0 : UInt8(truncatingIfNeeded: 0xFF00 >> bits)
            return pair.0 & mask == pair.1 & mask
        }
    }

    private static func bytes(_ address: String) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: 16)
        if inet_pton(AF_INET, address, &bytes) == 1 { return Array(bytes[..<4]) }
        return inet_pton(AF_INET6, address, &bytes) == 1 ? bytes : nil
    }

    /// An address that no server and no phone can have: none at all, the phone itself, or many at once.
    var isNobody: Bool {
        let ranges = isIPv6 ? ["::/127", "ff00::/8"] : ["0.0.0.0/8", "127.0.0.0/8", "224.0.0.0/3"]
        return ranges.contains { IPRange($0)?.contains(address) == true }
    }

    /// `255.255.255.0` for 24
    public var mask: String {
        let bits = length == 0 ? 0 : ~UInt32(0) << UInt32(32 - min(length, 32))
        return [24, 16, 8, 0].map { String(bits >> $0 & 0xFF) }.joined(separator: ".")
    }
}

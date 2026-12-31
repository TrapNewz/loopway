import Foundation

/// Reads one WireGuard file from Mullvad.
public enum ConfReader {
    public enum Problem: Error, Equatable {
        case notText, noKey, badKey, noAddress, badAddress, noServer, badServer, unknownName
    }

    public struct Result: Equatable, Sendable {
        public var identity: Identity
        public var server: Server
    }

    public static func read(name: String, data: Data) throws -> Result {
        guard data.count <= 64 << 10, let text = String(data: data, encoding: .utf8), !text.contains("\0") else {
            throw Problem.notText
        }
        guard let id = serverName(in: name) else { throw Problem.unknownName }

        // Keys may repeat (`Address` can stand on two lines). Whatever isn't known is left
        // out, also `PostUp` and the like: nothing in a file is ever run.
        var fields: [String: [String]] = [:]
        var section = ""
        var peers = 0
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.prefix { $0 != "#" && $0 != ";" }.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                section = line.lowercased()
                if section == "[peer]" { peers += 1 }
                continue
            }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = section + line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let values = line[line.index(after: equals)...].split(separator: ",")
            fields[key, default: []] += values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }

        guard let secret = fields["[interface]privatekey"]?.first else { throw Problem.noKey }
        guard let key = SecretKey(base64: secret) else { throw Problem.badKey }
        guard let addresses = fields["[interface]address"], !addresses.isEmpty else { throw Problem.noAddress }
        guard addresses.count <= 8, addresses.allSatisfy({ IPRange($0) != nil }) else { throw Problem.badAddress }
        let dns = (fields["[interface]dns"] ?? []).filter { IPRange($0) != nil && !$0.contains("/") }

        guard peers == 1, let publicKey = fields["[peer]publickey"]?.first, let endpoint = fields["[peer]endpoint"]?.first
        else { throw Problem.noServer }
        guard let normal = SecretKey(base64: publicKey)?.base64, let (host, port) = split(endpoint) else {
            throw Problem.badServer
        }
        return Result(
            identity: Identity(key: key, addresses: addresses, dns: Array(dns.prefix(4))),
            server: Server(id: id, publicKey: normal, host: host, port: port))
    }

    /// Mullvad's name anywhere in a file name: `ca-mtr-wg-301 (1).conf` counts too.
    public static func serverName(in file: String) -> String? {
        let name = file.lowercased()
        guard let match = name.firstMatch(of: #/(?:^|[^a-z0-9])([a-z]{2}-[a-z]{3}-wg-[0-9]{1,4})(?![0-9])/#) else { return nil }
        return String(match.1)
    }

    /// `1.2.3.4:51820` or `[2001:db8::1]:51820`. Mullvad never uses names here.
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
        guard !host.contains("/"), IPRange(host) != nil else { return nil }
        return (host, port)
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

    /// `255.255.255.0` for 24
    public var mask: String {
        let bits = length == 0 ? 0 : ~UInt32(0) << UInt32(32 - min(length, 32))
        return [24, 16, 8, 0].map { String(bits >> $0 & 0xFF) }.joined(separator: ".")
    }
}

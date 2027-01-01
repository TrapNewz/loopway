import Foundation

/// A private key. It can't be printed by accident: every way to turn it into text says "hidden".
public struct SecretKey: Hashable, Sendable, Codable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable
{
    /// Only for the Keychain and WireGuard.
    public let base64: String

    public init?(base64: String) {
        guard let data = Data(base64Encoded: base64), data.count == 32, data.contains(where: { $0 != 0 }) else {
            return nil
        }
        // One way to write it, whatever the file had.
        self.base64 = data.base64EncodedString()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let key = SecretKey(base64: try container.decode(String.self)) else {
            // Without the value: errors end up in logs.
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a key"))
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(base64)
    }

    /// Whether a piece of a text is as long as a key and has only its letters. Such a text is never shown.
    static func mayBe(in text: String) -> Bool {
        var length = 0
        for byte in text.utf8 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, UInt8(ascii: "+"), UInt8(ascii: "/"): length += 1
            default: length = 0
            }
            if length >= 42 { return true }
        }
        return false
    }

    public var description: String { "hidden" }
    public var debugDescription: String { "hidden" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// Who the phone is to a server. Some providers give one for all servers, some one for each.
/// Everything secret of a file is in here, and this goes only into the Keychain.
public struct Identity: Hashable, Sendable, Codable {
    public var key: SecretKey
    /// With their length, like `10.64.1.2/32`.
    public var addresses: [String]
    public var dns: [String]
    /// A second secret that some providers share with the server.
    public var presharedKey: SecretKey?
    /// Smaller than usual if the file says so.
    public var mtu: Int?
    /// The networks behind the server, if it isn't the whole internet.
    public var allowed: [String]?
    /// Networks that stay outside although `allowed` has them. Only an OpenVPN server says that.
    public var excluded: [String]?
    /// For a server that speaks OpenVPN. `key` is no key then, it only tells two files apart.
    public var openVPN: OpenVPN?

    public init(key: SecretKey, addresses: [String], dns: [String], presharedKey: SecretKey? = nil, mtu: Int? = nil, allowed: [String]? = nil) {
        (self.key, self.addresses, self.dns) = (key, addresses, dns)
        (self.presharedKey, self.mtu, self.allowed) = (presharedKey, mtu, allowed)
    }
}

public struct Server: Hashable, Sendable, Codable, Identifiable {
    /// Unique, and saved in choices and favourites. Often a name with its place in it, like
    /// `ca-mtr-wg-301`.
    public var id: String
    public var publicKey: String
    /// An address, or a name that has to be looked up.
    public var host: String
    public var port: UInt16
    /// Its place in `Import.identities`. Nothing means the first one.
    public var identity: Int?
    /// `ca-mtr`, or `ca-xxx` if only the country is known. Nothing means that `id` says it.
    /// `unknownPlace` if nobody does.
    public var place: String?
    /// What the file calls it, if `id` isn't a name for people.
    public var name: String?
    /// The rest of what an OpenVPN file says about its server: ports, ways and its name. Nothing for WireGuard.
    public var lines: String?
    /// The file it came from, as the user knows it. Nothing for those imported before 0.3.0.
    public var file: String?

    public static let unknownPlace = "zz"
    /// Behind the country, if the city isn't known.
    public static let unknownCity = "xxx"

    public init(
        id: String, publicKey: String, host: String, port: UInt16, identity: Int? = nil, place: String? = nil, name: String? = nil, file: String? = nil
    ) {
        (self.id, self.publicKey, self.host, self.port) = (id, publicKey, host, port)
        (self.identity, self.place, self.name, self.file) = (identity, place, name, file)
    }

    /// `ca`, or `zz` if it isn't known.
    public var country: String { String(city.prefix(2)) }
    /// `ca-mtr`. A server whose place nobody knows is a place of its own, so that it is measured
    /// like the others: `zz-` and its `id`.
    public var city: String {
        guard let place else { return String(id.prefix(6)) }
        return place == Self.unknownPlace ? "\(Self.unknownPlace)-\(id)" : place
    }
    /// `301`, or its name
    public var number: String { name ?? id.split(separator: "-").last.map(String.init) ?? id }

    /// Whether an app on this iPhone answers, and not a server. There is nothing to measure.
    public var isHere: Bool { Self.isHere(host) }

    static func isHere(_ host: String) -> Bool { ["127.0.0.0/8", "::1/128"].contains { IPRange($0)?.contains(host) == true } }
}

/// What Mullvad's public list says about a server.
public struct ServerFacts: Hashable, Sendable, Codable {
    public var isActive: Bool
    public var gigabits: Int

    public init(isActive: Bool, gigabits: Int) {
        self.isActive = isActive
        self.gigabits = gigabits
    }
}

public enum Choice: Hashable, Sendable, Codable {
    case smart
    /// "Smart Canada" and "Smart USA" are this, like every other country.
    case country(String)
    case city(String)
    case server(String)
}

extension Choice {
    /// Short text for saving, like `city:ca-mtr`.
    public var text: String {
        switch self {
        case .smart: "smart"
        case .country(let code): "country:\(code)"
        case .city(let code): "city:\(code)"
        case .server(let id): "server:\(id)"
        }
    }

    public init?(text: String) {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("smart", 1): self = .smart
        case ("country", 2): self = .country(parts[1])
        case ("city", 2): self = .city(parts[1])
        case ("server", 2): self = .server(parts[1])
        default: return nil
        }
    }
}

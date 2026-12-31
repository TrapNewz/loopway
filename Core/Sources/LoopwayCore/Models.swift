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

    public var description: String { "hidden" }
    public var debugDescription: String { "hidden" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// What all files of one Mullvad device share.
public struct Identity: Hashable, Sendable, Codable {
    public var key: SecretKey
    /// With their length, like `10.64.1.2/32`.
    public var addresses: [String]
    public var dns: [String]

    public init(key: SecretKey, addresses: [String], dns: [String]) {
        self.key = key
        self.addresses = addresses
        self.dns = dns
    }
}

public struct Server: Hashable, Sendable, Codable, Identifiable {
    /// Mullvad's name for it, like `ca-mtr-wg-301`.
    public var id: String
    public var publicKey: String
    public var host: String
    public var port: UInt16

    public init(id: String, publicKey: String, host: String, port: UInt16) {
        self.id = id
        self.publicKey = publicKey
        self.host = host
        self.port = port
    }

    /// `ca`
    public var country: String { String(id.prefix(2)) }
    /// `ca-mtr`
    public var city: String { String(id.prefix(6)) }
    /// `301`
    public var number: String { id.split(separator: "-").last.map(String.init) ?? id }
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

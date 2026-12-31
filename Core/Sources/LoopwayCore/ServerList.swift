import Foundation

/// Mullvad's public list of servers. Optional: without it, choosing works with the
/// imported files alone. Only their own servers are in there, so without one of those nobody
/// asks for it.
public enum ServerList {
    public static let address = "https://api.mullvad.net/www/relays/wireguard/"

    /// Whether the list could say something about one of them.
    public static func isNeeded(for servers: some Sequence<Server>) -> Bool {
        servers.contains { $0.place == nil && ConfReader.serverName(in: $0.id) == $0.id }
    }

    private struct Relay: Decodable {
        var hostname: String
        var active: Bool?
        var network_port_speed: Int?
    }

    /// One strange entry doesn't spoil the others.
    private struct Lenient: Decodable {
        var relay: Relay?
        init(from decoder: Decoder) throws { relay = try? Relay(from: decoder) }
    }

    public static func read(_ data: Data) -> [String: ServerFacts]? {
        guard data.count < 8 << 20, let list = try? JSONDecoder().decode([Lenient].self, from: data) else { return nil }
        var facts: [String: ServerFacts] = [:]
        for relay in list.compactMap(\.relay) {
            facts[relay.hostname] = ServerFacts(
                isActive: relay.active ?? true, gigabits: max(0, min(relay.network_port_speed ?? 0, 1000)))
        }
        return facts.isEmpty ? nil : facts
    }
}

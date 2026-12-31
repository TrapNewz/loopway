import Foundation
import LoopwayCore
import Network
import NetworkExtension
import WireGuardKit

/// WireGuardKit with async functions, and our plan turned into what iOS wants.
/// The adapter does everything on a queue of its own, so it can be used from anywhere.
final class Backend: @unchecked Sendable {
    enum Problem: Error, CustomStringConvertible {
        case badConfiguration

        var description: String { "no server in the files fits what was chosen, or something in its file can't be used" }
    }

    private let adapter: WireGuardAdapter

    init(provider: NEPacketTunnelProvider, log: Log) {
        adapter = WireGuardAdapter(with: provider) { level, message in
            // Its housekeeping would push everything that matters out of the log.
            guard level == .error || !message.contains("Routine:") && !message.contains("UAPI:") else { return }
            log.add(LogBook.wireGuard + message, isError: level == .error)
        }
    }

    /// `address` is where the server is. Its file may only have a name, and that was looked up
    /// before. Without any the tunnel is there, and what wants out waits.
    func start(_ settings: TunnelSettings, _ identity: Identity?, server: Server?, address: String?) async throws {
        let setup = try Self.setup(settings, identity, server, address)
        try await run { [adapter] in adapter.start(setup, completionHandler: $0) }
    }

    func update(_ settings: TunnelSettings, _ identity: Identity?, server: Server?, address: String?) async throws {
        let setup = try Self.setup(settings, identity, server, address)
        try await run { [adapter] in adapter.update(setup, completionHandler: $0) }
    }

    func stop() async { try? await run { [adapter] in adapter.stop(completionHandler: $0) } }

    func statistics() async -> TunnelStatistics? {
        await withCheckedContinuation { done in adapter.getStatistics { done.resume(returning: $0) } }
    }

    private func run(_ work: (@escaping (WireGuardAdapterError?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            work { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            }
        }
    }

    private static func setup(_ settings: TunnelSettings, _ identity: Identity?, _ server: Server?, _ address: String?) throws -> TunnelSetup {
        let plan = NetworkPlan(settings: settings, identity: identity)
        var configuration: TunnelConfiguration?
        if settings.mode.hasVPN {
            guard let server, let identity, let key = PrivateKey(base64Key: identity.key.base64),
                let publicKey = PublicKey(base64Key: server.publicKey), let port = NWEndpoint.Port(rawValue: server.port)
            else { throw Problem.badConfiguration }
            var peer = PeerConfiguration(publicKey: publicKey)
            peer.preSharedKey = identity.presharedKey.flatMap { PreSharedKey(base64Key: $0.base64) }
            peer.endpoint = address.map { Endpoint(host: NWEndpoint.Host($0), port: port) }
            peer.allowedIPs = plan.carried.compactMap { IPAddressRange(from: "\($0.address)/\($0.length)") }
            // Keeps the way back open in routers, so that notifications arrive.
            peer.persistentKeepAlive = 25
            configuration = TunnelConfiguration(name: nil, interface: InterfaceConfiguration(privateKey: key), peers: [peer])
        }
        return TunnelSetup(
            wireGuard: configuration, isLoopbackOn: settings.mode.hasLoopback, lookups: plan.lookups,
            networkSettings: networkSettings(plan), networkKey: "\(plan)")
    }

    private static func networkSettings(_ plan: NetworkPlan) -> NEPacketTunnelNetworkSettings {
        // iOS wants an address here and shows it in Settings. It is not used for anything.
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = NSNumber(value: plan.mtu)
        let four = plan.addresses.filter { !$0.isIPv6 }
        if !four.isEmpty {
            let ipv4 = NEIPv4Settings(addresses: four.map(\.address), subnetMasks: four.map(\.mask))
            ipv4.includedRoutes = routes4(plan.included)
            ipv4.excludedRoutes = routes4(plan.excluded)
            settings.ipv4Settings = ipv4
        }
        let six = plan.addresses.filter(\.isIPv6)
        if !six.isEmpty {
            // iOS ignores anything smaller than /120, WireGuard's own app does the same.
            let ipv6 = NEIPv6Settings(addresses: six.map(\.address), networkPrefixLengths: six.map { NSNumber(value: min(120, $0.length)) })
            ipv6.includedRoutes = routes6(plan.included)
            ipv6.excludedRoutes = routes6(plan.excluded)
            settings.ipv6Settings = ipv6
        }
        if !plan.dns.isEmpty {
            let dns = dnsSettings(plan)
            // Every lookup goes there.
            dns.matchDomains = [""]
            // Never the DNS of the network around the tunnel, also when this one doesn't answer.
            dns.allowFailover = false
            settings.dnsSettings = dns
        }
        return settings
    }

    /// Encrypted lookups go to the same addresses. iOS may ask one of them for the name of the
    /// server first, in plain, and checks the certificate for that name.
    private static func dnsSettings(_ plan: NetworkPlan) -> NEDNSSettings {
        switch plan.dnsKind {
        case .plain: return NEDNSSettings(servers: plan.dns)
        case .https(let url):
            let dns = NEDNSOverHTTPSSettings(servers: plan.dns)
            dns.serverURL = url
            return dns
        case .tls(let host):
            let dns = NEDNSOverTLSSettings(servers: plan.dns)
            dns.serverName = host
            return dns
        }
    }

    private static func routes4(_ ranges: [IPRange]) -> [NEIPv4Route] {
        ranges.filter { !$0.isIPv6 }.map { NEIPv4Route(destinationAddress: $0.address, subnetMask: $0.mask) }
    }

    private static func routes6(_ ranges: [IPRange]) -> [NEIPv6Route] {
        ranges.filter(\.isIPv6).map { NEIPv6Route(destinationAddress: $0.address, networkPrefixLength: NSNumber(value: $0.length)) }
    }
}

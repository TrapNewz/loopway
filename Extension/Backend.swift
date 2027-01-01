import Foundation
import LoopwayCore
import Network
import NetworkExtension
import Synchronization
import WireGuardKit

/// WireGuardKit with async functions, and our plan turned into what iOS wants. For a server that
/// speaks OpenVPN the adapter only carries packets to `Carrier`, which does the rest.
///
/// The adapter does everything on a queue of its own, so it can be used from anywhere. Only one
/// `start`, `update` or `stop` at a time, though: the engine sees to that.
final class Backend: @unchecked Sendable {
    enum Problem: Error, CustomStringConvertible {
        case badConfiguration

        var description: String { "no server in the files fits what was chosen, or something in its file can't be used" }
    }

    private let adapter: WireGuardAdapter
    private let log: Log
    /// Nothing if iOS has no sockets left, which never happens.
    private let carrier: Carrier?
    private let carried = Mutex<Carried?>(nil)
    /// Held while iOS gets new settings. The server and the user can both want some.
    private let settling = NSLock()

    /// What the connection to an OpenVPN server is about.
    private struct Carried: Equatable {
        var settings: TunnelSettings
        var identity: Identity
        var server: Server
        var address: String?
        /// The same one, as it is called in this network.
        var reached: String?
        /// What the server wants the tunnel to be like, once it has said so.
        var answer: String?

        /// The same connection, whatever the tunnel around it is like.
        func isSame(as other: Carried) -> Bool { identity == other.identity && server == other.server && address == other.address }
    }

    init(provider: NEPacketTunnelProvider, log: Log) {
        self.log = log
        carrier = try? Carrier(log: log)
        adapter = WireGuardAdapter(with: provider) { level, message in
            // Its housekeeping would push everything that matters out of the log.
            guard level == .error || !message.contains("Routine:") && !message.contains("UAPI:") else { return }
            log.add(LogBook.wireGuard + message, isError: level == .error)
        }
    }

    /// `address` is where the server is. Its file may only have a name, and that was looked up
    /// before. Without any the tunnel is there, and what wants out waits.
    func start(_ settings: TunnelSettings, _ identity: Identity?, server: Server?, address: String?) async throws {
        if settings.mode.hasVPN, let server, let identity, identity.openVPN != nil { return try await carry(settings, identity, server, address, isStart: true) }
        let setup = try Self.setup(settings, identity, server, address)
        try await run { [adapter] in adapter.start(setup, completionHandler: $0) }
    }

    func update(_ settings: TunnelSettings, _ identity: Identity?, server: Server?, address: String?) async throws {
        if settings.mode.hasVPN, let server, let identity, identity.openVPN != nil { return try await carry(settings, identity, server, address, isStart: false) }
        let setup = try Self.setup(settings, identity, server, address)
        await endCarrying()
        try await run { [adapter] in adapter.update(setup, completionHandler: $0) }
    }

    func stop() async {
        await endCarrying()
        try? await run { [adapter] in adapter.stop(completionHandler: $0) }
    }

    func statistics() async -> TunnelStatistics? {
        let tunnel = await withCheckedContinuation { done in adapter.getStatistics { done.resume(returning: $0) } }
        guard let tunnel, carried.withLock({ $0 != nil }) else { return tunnel }
        // Without numbers it has ended, and `ending` says why.
        let numbers = await carrier?.numbers()
        // The library watches by itself whether the server is still there. So there is always a
        // new sign of life as long as it says so.
        return TunnelStatistics(
            received: numbers?.received ?? 0, sent: numbers?.sent ?? 0, handshake: numbers?.isConnected == true ? Int64(Date.now.timeIntervalSince1970) : 0,
            turnedAround: tunnel.turnedAround)
    }

    // MARK: OpenVPN

    /// Whether the connection has ended by itself, and why. Nothing for WireGuard, which never does.
    func ending() async -> Carrier.Ending? {
        guard let what = carried.withLock({ $0 }), what.address != nil else { return nil }
        if let ending = await carrier?.ending() { return ending }
        return await carrier?.numbers() == nil ? .other : nil
    }

    /// WireGuard's own adapter watches the network itself.
    func network(isOnline: Bool) async { await carrier?.network(isOnline: isOnline) }

    /// Whether the server has to be called another way in the network the phone is in now.
    func isElsewhere() async -> Bool {
        guard let what = carried.withLock({ $0 }), let address = what.address, let reached = what.reached else { return false }
        let new = Self.names(of: address)
        return !new.isEmpty && !new.contains(reached)
    }

    private func endCarrying() async {
        // First, so that an answer that comes now isn't for anyone anymore.
        carried.withLock { $0 = nil }
        await carrier?.stop()
    }

    private func carry(_ settings: TunnelSettings, _ identity: Identity, _ server: Server, _ address: String?, isStart: Bool) async throws {
        guard let carrier else { throw Carrier.Problem.noSockets }
        var new = Carried(settings: settings, identity: identity, server: server, address: address, reached: address.map { Self.names(of: $0).first ?? $0 })
        let old = carried.withLock { $0 }
        if let old, old.isSame(as: new), old.settings != settings {
            // Only what is around it.
            carried.withLock { $0?.settings = settings }
            return try await settle(with: carrier, isStart: false)
        }
        await carrier.stop()
        // Another server of the same provider mostly wants the same. Then iOS has nothing to
        // change, which would interrupt everything for a moment.
        if old?.identity == identity { new.answer = old?.answer }
        carried.withLock { [new] in $0 = new }
        // What wants out waits in the tunnel from now on, instead of going around it.
        try await settle(with: carrier, isStart: isStart)
        guard let reached = new.reached, let profile = identity.openVPN else { return }
        try await carrier.start(profile.file(for: server, at: reached), profile.login) { [weak self, weak carrier] answer in
            guard let self, let carrier else { return false }
            let before = carried.withLock { now in
                defer { now?.answer = answer }
                return now?.answer
            }
            tell(identity.answered(answer))
            do { try settleNow(with: carrier, isStart: false) } catch is CancellationError { return false } catch {
                log.add("iOS didn't take what the server wants: \(error)", isError: true)
                // Or every other server would fail with it as well, before it could say anything.
                carried.withLock { $0?.answer = before }
                return false
            }
            return true
        }
    }

    private func settle(with carrier: Carrier, isStart: Bool) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global().async { done.resume(with: Result { try self.settleNow(with: carrier, isStart: isStart) }) }
        }
    }

    /// Waits for iOS. Whoever comes second finds the newest of everything.
    private func settleNow(with carrier: Carrier, isStart: Bool) throws {
        settling.lock()
        defer { settling.unlock() }
        guard let now = carried.withLock({ $0 }) else { throw CancellationError() }
        let plan = NetworkPlan(settings: now.settings, identity: now.answer.map(now.identity.answered) ?? now.identity)
        let setup = TunnelSetup(
            wireGuard: nil, isLoopbackOn: now.settings.mode.hasLoopback, socket: carrier.inside, networkSettings: Self.networkSettings(plan), networkKey: "\(plan)")
        let isDone = DispatchSemaphore(value: 0)
        let problem = Mutex<(any Error)?>(nil)
        let end: @Sendable (WireGuardAdapterError?) -> Void = { error in
            problem.withLock { $0 = error }
            isDone.signal()
        }
        if isStart { adapter.start(setup, completionHandler: end) } else { adapter.update(setup, completionHandler: end) }
        isDone.wait()
        if let problem = problem.withLock({ $0 }) { throw problem }
    }

    /// What goes around the VPN because the server wants it so.
    private func tell(_ identity: Identity) {
        if !identity.takesInternet { log.add("The server only wants some networks. Everything else goes around the VPN") } else if identity.excluded != nil {
            log.add("The server leaves some networks out of the VPN")
        }
    }

    /// Networks with IPv6 alone have another address for everyone who only has IPv4. iOS knows it,
    /// but maybe not in the first moment. Then the answer is empty.
    private static func names(of address: String) -> [String] {
        guard !address.contains(":") else { return [address] }
        var (hints, found) = (addrinfo(), UnsafeMutablePointer<addrinfo>?.none)
        (hints.ai_family, hints.ai_socktype) = (AF_UNSPEC, SOCK_DGRAM)
        guard getaddrinfo(address, nil, &hints, &found) == 0 else { return [] }
        defer { freeaddrinfo(found) }
        var all: [String] = []
        var next = found
        while let one = next {
            if one.pointee.ai_family == AF_INET { return [address] }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(one.pointee.ai_addr, one.pointee.ai_addrlen, &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 {
                all.append(text.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
            }
            next = one.pointee.ai_next
        }
        return all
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

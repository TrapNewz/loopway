import Foundation
import LoopwayCore
import NetworkExtension

/// The packet tunnel extension.
@MainActor
final class RealTunnel: Tunnel {
    private var manager: NETunnelProviderManager?
    private var watching: Task<Void, Never>?
    var changed: () -> Void = {}

    init() {
        watching = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEVPNStatusDidChange).map({ _ in () }) { self?.changed() }
        }
    }

    var isInstalled: Bool { manager != nil }

    var state: TunnelState {
        switch manager?.connection.status {
        case .connected, .reasserting: .on
        case .connecting: .starting
        case .disconnecting: .stopping
        default: .off
        }
    }

    /// Signing tools like Feather change the bundle IDs, so the extension is asked for its own.
    private static func extensionID() throws -> String {
        let folder = Bundle.main.builtInPlugInsURL
        let parts = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        for part in parts where part.pathExtension == "appex" {
            guard let bundle = Bundle(url: part), let id = bundle.bundleIdentifier,
                let about = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
                about["NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel"
            else { continue }
            let profile = try? Data(contentsOf: part.appending(path: "embedded.mobileprovision"))
            if Signature.vpn(profile: profile) == .missing { throw Trouble.noEntitlement }
            return id
        }
        throw Trouble.noExtension
    }

    private static func checkSignature() throws {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        if Signature.vpn(profile: profile) == .missing { throw Trouble.noEntitlement }
    }

    func load() async {
        manager = try? await NETunnelProviderManager.loadAllFromPreferences().first
        changed()
    }

    func install(_ settings: TunnelSettings, _ auto: AutoConnect) async throws {
        try Self.checkSignature()
        let id = try Self.extensionID()
        let manager = self.manager ?? NETunnelProviderManager()
        let about = NETunnelProviderProtocol()
        about.providerBundleIdentifier = id
        about.serverAddress = "Loopway"
        // iOS then lets nothing out while the VPN is on but has no server. With the loopback
        // alone there is no way out, so it would cut the phone off.
        about.includeAllNetworks = settings.mode.hasVPN && settings.blocksWithoutVPN
        about.excludeLocalNetworks = settings.allowsLocalNetwork
        about.enforceRoutes = settings.mode.hasVPN && !settings.allowsLocalNetwork
        manager.protocolConfiguration = about
        manager.localizedDescription = "Loopway"
        manager.isEnabled = true
        manager.onDemandRules = auto.rules.map(Self.rule)
        manager.isOnDemandEnabled = auto.isOn && (state == .on || state == .starting || manager.isOnDemandEnabled)
        do {
            try await manager.saveToPreferences()
            // Without this the first start fails: iOS changes what it saved.
            try await manager.loadFromPreferences()
        } catch { throw Self.trouble(error) }
        self.manager = manager
        changed()
    }

    private static func rule(_ rule: AutoConnect.Rule) -> NEOnDemandRule {
        let result: NEOnDemandRule
        switch rule {
        case .leaveAlone(let names):
            result = NEOnDemandRuleIgnore()
            result.interfaceTypeMatch = .wiFi
            result.ssidMatch = names
        case .connect(let network):
            result = NEOnDemandRuleConnect()
            result.interfaceTypeMatch = network == .wiFi ? .wiFi : .cellular
        case .leaveAloneOn(let network):
            result = NEOnDemandRuleIgnore()
            result.interfaceTypeMatch = network == .wiFi ? .wiFi : .cellular
        }
        return result
    }

    private static func trouble(_ error: any Error) -> Trouble {
        if let trouble = error as? Trouble { return trouble }
        let error = error as NSError
        // iOS says "permission denied" for two different things: a missing entitlement, and
        // "Don't Allow". The profile was already checked, so here it was the person.
        if error.domain == NEVPNErrorDomain, error.code == NEVPNError.Code.configurationReadWriteFailed.rawValue { return .notAllowed }
        return .other(error.localizedDescription)
    }

    func start(_ payload: Payload, _ auto: AutoConnect) async throws {
        try await install(payload.settings, auto)
        guard let manager, let session = manager.connection as? NETunnelProviderSession else { throw Trouble.noExtension }
        do {
            try session.startVPNTunnel(options: [Payload.optionKey: Wire.pack(payload) as NSData])
            if auto.isOn, !manager.isOnDemandEnabled {
                manager.isOnDemandEnabled = true
                try await manager.saveToPreferences()
            }
        } catch { throw Self.trouble(error) }
    }

    func stop() async {
        guard let manager else { return }
        // Or iOS would start it again at once.
        if manager.isOnDemandEnabled {
            manager.isOnDemandEnabled = false
            try? await manager.saveToPreferences()
        }
        manager.connection.stopVPNTunnel()
    }

    func send(_ request: Request) async -> Answer? {
        guard state == .on || state == .starting, let session = manager?.connection as? NETunnelProviderSession,
            let data = try? Wire.pack(request)
        else { return nil }
        let answer: Data? = await withCheckedContinuation { done in
            // iOS drops the answer when the extension ends meanwhile. Nobody may wait forever.
            let once = Once(done)
            do { try session.sendProviderMessage(data) { once.resume($0) } } catch { once.resume(nil) }
            Task {
                try? await Task.sleep(for: .seconds(10))
                once.resume(nil)
            }
        }
        return answer.flatMap { try? Wire.unpack(Answer.self, from: $0) }
    }

    func lastProblem() async -> String? {
        guard let connection = manager?.connection else { return nil }
        do {
            try await connection.fetchLastDisconnectError()
            return nil
        } catch { return error.localizedDescription }
    }

    func remove() async throws {
        guard let manager else { return }
        if state == .on {
            guard await send(.forget) == .done else { throw Trouble.other(t("trouble.forget")) }
            await stop()
        } else if let session = manager.connection as? NETunnelProviderSession {
            // Only the extension can reach its own Keychain, so it is started just for that,
            // and ends by itself.
            manager.isOnDemandEnabled = false
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            try session.startVPNTunnel(options: [Payload.forgetKey: NSNumber(value: true)])
            for _ in 0..<40 where state == .off { try await Task.sleep(for: .milliseconds(50)) }
            for _ in 0..<100 where state != .off { try await Task.sleep(for: .milliseconds(50)) }
        }
        try await manager.removeFromPreferences()
        self.manager = nil
        changed()
    }
}

/// Resumes a continuation once, whoever comes first.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Data?, Never>?

    init(_ done: CheckedContinuation<Data?, Never>) { self.done = done }

    func resume(_ data: Data?) {
        let waiting = lock.withLock { () -> CheckedContinuation<Data?, Never>? in
            defer { done = nil }
            return done
        }
        waiting?.resume(returning: data)
    }
}

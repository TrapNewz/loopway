import Foundation
import LoopwayCore
import NetworkExtension

/// The packet tunnel extension.
@MainActor
final class RealTunnel: Tunnel {
    private var manager: NETunnelProviderManager?
    private var watching: Task<Void, Never>?
    private(set) var log = LogBook()
    private var lastState = TunnelState.off
    var changed: () -> Void = {}

    init() {
        watching = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEVPNStatusDidChange).map({ _ in () }) { self?.note() }
        }
        log.add(Self.signature)
    }

    private func note() {
        if state != lastState {
            lastReport = ""
            log.add("iOS says: \(state)")
        }
        lastState = state
        changed()
    }

    /// What this copy was signed with. Without names or numbers of the team, so that it can be
    /// shared.
    private static var signature: String {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        let about = Bundle.main.infoDictionary
        let version = "\(about?["CFBundleShortVersionString"] ?? "?") (\(about?["CFBundleVersion"] ?? "?")), iOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        var parts = ["Loopway \(version). App \(Bundle.main.bundleIdentifier ?? "?"): Network Extensions \(Signature.vpn(profile: profile)), profile fits its ID: \(fits(Bundle.main.bundleIdentifier, profile))"]
        if let part = extensionPart(), let id = part.bundleIdentifier {
            let own = try? Data(contentsOf: part.bundleURL.appending(path: "embedded.mobileprovision"))
            parts.append("VPN part \(id): Network Extensions \(Signature.vpn(profile: own)), own profile \(own == nil ? "no" : "yes"), profile fits its ID: \(fits(id, own ?? profile))")
        } else { parts.append("The VPN part is missing") }
        return parts.joined(separator: ". ")
    }

    private static func fits(_ id: String?, _ profile: Data?) -> String {
        id.flatMap { Signature.covers($0, profile: profile) }.map { $0 ? "yes" : "NO" } ?? "unknown"
    }

    private static func extensionPart() -> Bundle? {
        let folder = Bundle.main.builtInPlugInsURL
        let parts = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        return parts.lazy.filter { $0.pathExtension == "appex" }.compactMap(Bundle.init(url:)).first {
            let about = $0.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
            return about?["NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel"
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
        guard let part = extensionPart(), let id = part.bundleIdentifier else { throw Trouble.noExtension }
        let profile = try? Data(contentsOf: part.bundleURL.appending(path: "embedded.mobileprovision"))
        if Signature.vpn(profile: profile) == .missing { throw Trouble.noEntitlement }
        return id
    }

    private static func checkSignature() throws {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        if Signature.vpn(profile: profile) == .missing { throw Trouble.noEntitlement }
    }

    func load() async {
        do { manager = try await NETunnelProviderManager.loadAllFromPreferences().first } catch {
            log.add("iOS didn't show the saved VPN: \(Self.about(error))", isError: true)
        }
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
        } catch {
            log.add("iOS didn't save the VPN: \(Self.about(error))", isError: true)
            throw Self.trouble(error)
        }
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

    /// With domain and number, for the log.
    private static func about(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.localizedDescription) (\(error.domain) \(error.code))"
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
            var payload = payload
            payload.line = usualLine()
            let data = try Wire.pack(payload)
            log.add("Starting, \(payload.settings.mode.rawValue), \(payload.servers.count) servers, \(data.count) bytes")
            try session.startVPNTunnel(options: [Payload.optionKey: data as NSData])
        } catch {
            log.add("iOS didn't start the VPN: \(Self.about(error))", isError: true)
            throw Self.trouble(error)
        }
        if auto.isOn, !manager.isOnDemandEnabled {
            manager.isOnDemandEnabled = true
            // The VPN runs either way.
            do { try await manager.saveToPreferences() } catch { log.add("iOS didn't save connecting by itself: \(Self.about(error))", isError: true) }
        }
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

    /// Kept here, so that nobody has to look into the Keychain every second.
    private var line: Line?

    private func usualLine() -> Line? {
        if line == nil { line = DirectLine.load { report($0, isError: true) } }
        return line
    }

    func send(_ request: Request) async -> Answer? {
        guard state != .off else { return nil }
        var request = request
        if case .apply(var payload) = request {
            payload.line = usualLine()
            request = .apply(payload)
        }
        guard let data = try? Wire.pack(request) else { return nil }
        // The own line first: iOS's way depends on the signature.
        var why = "no line"
        if let line = usualLine() {
            switch await DirectLine.ask(data, line) {
            case .answered(let data): return read(data, "directly")
            case .silent:
                report("The VPN part took a question and didn't answer in 4 seconds", isError: true)
                return nil
            case .nobody(let reason): why = reason
            }
        }
        // While it starts or ends, only the own line can work.
        if state != .on {
            if state == .starting { report("The VPN part doesn't listen yet: \(why)") }
            return nil
        }
        guard let session = manager?.connection as? NETunnelProviderSession else { return nil }
        let reply: Reply = await withCheckedContinuation { done in
            // iOS drops the answer when the extension ends meanwhile. Nobody may wait forever.
            let once = Once(done)
            // `@Sendable`: iOS may answer on any thread.
            do { try session.sendProviderMessage(data) { @Sendable in once.resume(.answered($0)) } } catch {
                once.resume(.refused(Self.about(error)))
            }
            Task {
                try? await Task.sleep(for: .seconds(4))
                once.resume(.silent)
            }
        }
        // Why there is no answer is the only thing that helps to find out more.
        switch reply {
        case .answered(let data?): return read(data, "through iOS")
        case .answered(nil): report("No answer. Directly: \(why). iOS: an empty answer", isError: true)
        case .refused(let reason): report("No answer. Directly: \(why). iOS: \(reason)", isError: true)
        case .silent: report("No answer. Directly: \(why). iOS: nothing in 4 seconds", isError: true)
        }
        return nil
    }

    private func read(_ data: Data, _ way: String) -> Answer? {
        do {
            let answer = try Wire.unpack(Answer.self, from: data)
            report("The VPN part answers \(way)")
            return answer
        } catch {
            report("The VPN part answered \(way) with \(data.count) bytes that can't be read: \(Self.about(error))", isError: true)
            return nil
        }
    }

    private var lastReport = ""

    /// Only when it changed: the question is asked every second.
    private func report(_ text: String, isError: Bool = false) {
        guard text != lastReport else { return }
        lastReport = text
        log.add(text, isError: isError)
    }

    func note(_ text: String, isError: Bool) { log.add(text, isError: isError) }

    func lastProblem() async -> String? {
        guard let connection = manager?.connection else { return nil }
        do {
            try await connection.fetchLastDisconnectError()
            log.add("The VPN part ended, and iOS gives no reason", isError: true)
            return nil
        } catch {
            log.add("The VPN part ended: \(Self.about(error))", isError: true)
            return Self.about(error)
        }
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
        DirectLine.forget()
        line = nil
        changed()
    }
}

/// What came of a question to the VPN part.
private enum Reply: Sendable {
    case answered(Data?)
    case refused(String)
    case silent
}

/// Resumes a continuation once, whoever comes first.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Reply, Never>?

    init(_ done: CheckedContinuation<Reply, Never>) { self.done = done }

    func resume(_ reply: Reply) {
        let waiting = lock.withLock { () -> CheckedContinuation<Reply, Never>? in
            defer { done = nil }
            return done
        }
        waiting?.resume(returning: reply)
    }
}

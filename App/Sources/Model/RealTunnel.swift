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
        // iOS breaks sockets into the tunnel when its routes change. Writing to one must be an
        // error, not the end of the app.
        signal(SIGPIPE, SIG_IGN)
        watching = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEVPNStatusDidChange).map({ _ in () }) { self?.note() }
        }
        log.add(Self.signature)
    }

    private func note() {
        if state != lastState {
            (lastReport, unheard) = ("", nil)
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
        do { manager = Self.best(of: try await NETunnelProviderManager.loadAllFromPreferences()) } catch {
            log.add("iOS didn't show the saved VPN: \(Self.about(error))", isError: true)
        }
        changed()
    }

    /// Usually there is one. If more were left behind, the one that runs counts, then the one
    /// that is switched on, then the one for this VPN part.
    private static func best(of all: [NETunnelProviderManager]) -> NETunnelProviderManager? {
        let id = extensionPart()?.bundleIdentifier
        let rank = { (manager: NETunnelProviderManager) -> Int in
            let isRunning = ![.invalid, .disconnected].contains(manager.connection.status)
            let isFitting = (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == id
            return (isRunning ? 4 : 0) + (manager.isEnabled ? 2 : 0) + (isFitting ? 1 : 0)
        }
        return all.max { rank($0) < rank($1) }
    }

    /// As iOS has it right now: it may have been changed or deleted in Settings, and iOS doesn't
    /// save over that. A second new one would stand in Settings twice.
    private func newest() async throws -> NETunnelProviderManager {
        if let manager {
            do { try await manager.loadFromPreferences() } catch { log.add("iOS didn't show the saved VPN: \(Self.about(error))", isError: true) }
            if manager.connection.status != .invalid { return manager }
        }
        return Self.best(of: try await NETunnelProviderManager.loadAllFromPreferences()) ?? NETunnelProviderManager()
    }

    func install(_ settings: TunnelSettings, _ auto: AutoConnect) async throws { try await install(settings, auto, for: nil) }

    /// `start` is what the VPN part gets now. Without it, it keeps its copy from the last start, and iOS
    /// may start it with that.
    private func install(_ settings: TunnelSettings, _ auto: AutoConnect, for start: Payload?) async throws {
        try Self.checkSignature()
        let id = try Self.extensionID()
        do {
            do { try await save(id, settings, auto, start) } catch let error as NSError where Self.isStale(error) {
                // Something else saved in the same moment.
                try await save(id, settings, auto, start)
            }
        } catch {
            log.add("iOS didn't save the VPN: \(Self.about(error))", isError: true)
            throw Self.trouble(error)
        }
        changed()
    }

    private static func isStale(_ error: NSError) -> Bool {
        error.domain == NEVPNErrorDomain && error.code == NEVPNError.Code.configurationStale.rawValue
    }

    private static let someNetworks = "someNetworks", hasVPN = "hasVPN"

    private func save(_ id: String, _ settings: TunnelSettings, _ auto: AutoConnect, _ start: Payload?) async throws {
        let isWanted = state == .on || state == .starting
        let manager = try await newest()
        let old = (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        let isPartial = start.map { !$0.takesInternet } ?? (old?[Self.someNetworks] as? Bool ?? false)
        // A DNS or the loopback alone would cut the phone off as well. So whether iOS blocks goes by what
        // it would start, not by what was chosen since.
        let started = start?.settings.mode.hasVPN ?? old?[Self.hasVPN] as? Bool
        let hasVPN = started ?? settings.mode.hasVPN
        let about = NETunnelProviderProtocol()
        about.providerConfiguration = [Self.someNetworks: isPartial]
        if let started { about.providerConfiguration?[Self.hasVPN] = started }
        about.providerBundleIdentifier = id
        about.serverAddress = "Loopway"
        // iOS then lets nothing out while the VPN is on but has no server. With the loopback
        // alone there is no way out, so it would cut the phone off. The same with a server that
        // only leads into some networks, see `Payload.cutsOff`.
        about.includeAllNetworks = hasVPN && settings.blocksWithoutVPN && !isPartial
        about.excludeLocalNetworks = settings.allowsLocalNetwork
        about.enforceRoutes = hasVPN && !settings.allowsLocalNetwork
        manager.protocolConfiguration = about
        manager.localizedDescription = "Loopway"
        manager.isEnabled = true
        manager.onDemandRules = auto.rules.map(Self.rule)
        manager.isOnDemandEnabled = auto.isOn && (isWanted || manager.isOnDemandEnabled)
        try await manager.saveToPreferences()
        // Without this the first start fails: iOS changes what it saved.
        try await manager.loadFromPreferences()
        self.manager = manager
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
        try await install(payload.settings, auto, for: payload)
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
        // Or iOS would start it again at once. It may have been switched on in Settings.
        do {
            try await manager.loadFromPreferences()
            if manager.isOnDemandEnabled {
                manager.isOnDemandEnabled = false
                try await manager.saveToPreferences()
            }
        } catch { log.add("iOS didn't save that the VPN stays off, so it may start again: \(Self.about(error))", isError: true) }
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
        // The VPN part keeps what it gets for the next time iOS starts it, so the line has to
        // be in there.
        switch request {
        case .apply(var payload):
            payload.line = usualLine()
            request = .apply(payload)
        case .refresh(var payload):
            payload.line = usualLine()
            request = .refresh(payload)
        case .status, .log, .measure, .forget: break
        }
        guard let data = try? Wire.pack(request) else {
            report("A question to the VPN part could not be packed", isError: true)
            return nil
        }
        let seconds = Self.patience(request)
        // The own line first: iOS's way depends on the signature.
        var why = "no line"
        if let line = usualLine() {
            switch await DirectLine.ask(data, line, seconds: seconds) {
            case .answered(let data): return read(data, "directly")
            case .silent:
                report("The VPN part took a question and didn't answer in \(seconds) seconds", isError: true)
                return nil
            case .nobody(let reason): why = reason
            }
        }
        // While it starts or ends, only the own line can work.
        if state != .on {
            if state == .starting {
                // Normal in the first moment.
                let since = unheard ?? .now
                unheard = since
                if since.duration(to: .now) > .seconds(3) { report("The VPN part doesn't listen yet: \(why)", isError: true) }
            }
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
                try? await Task.sleep(for: .seconds(seconds))
                once.resume(.silent)
            }
        }
        // Why there is no answer is the only thing that helps to find out more.
        switch reply {
        case .answered(let data?): return read(data, "through iOS")
        case .answered(nil): report("No answer. Directly: \(why). iOS: an empty answer", isError: true)
        case .refused(let reason): report("No answer. Directly: \(why). iOS: \(reason)", isError: true)
        case .silent: report("No answer. Directly: \(why). iOS: nothing in \(seconds) seconds", isError: true)
        }
        return nil
    }

    private func read(_ data: Data, _ way: String) -> Answer? {
        do {
            let answer = try Wire.unpack(Answer.self, from: data)
            unheard = nil
            report("The VPN part answers \(way)")
            return answer
        } catch {
            report("The VPN part answered \(way) with \(data.count) bytes that can't be read: \(Self.about(error))", isError: true)
            return nil
        }
    }

    /// Seconds. A change is answered when it is done: iOS can take 5 seconds for new routes, and
    /// `refresh` measures first.
    private static func patience(_ request: Request) -> Int {
        switch request {
        case .status, .log, .measure, .forget: 4
        case .apply, .refresh: 15
        }
    }

    private var lastReport = ""
    /// Since when the VPN part starts without listening.
    private var unheard: ContinuousClock.Instant?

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
        // It may have been changed or deleted in Settings meanwhile.
        let found = try await newest()
        manager = found.protocolConfiguration == nil ? nil : found
        if state == .starting || state == .stopping {
            // Halfway it can neither be asked nor started to delete its copy.
            await stop()
            for _ in 0..<100 where state != .off { try await Task.sleep(for: .milliseconds(50)) }
        }
        if state == .on {
            guard await send(.forget) == .done else { throw Trouble.other(t("trouble.forget")) }
            await stop()
        } else if let manager, let session = manager.connection as? NETunnelProviderSession {
            // Only the extension can reach its own Keychain, so it is started just for that,
            // and ends by itself. iOS starts nothing while another VPN is the chosen one.
            manager.isOnDemandEnabled = false
            manager.isEnabled = true
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            try session.startVPNTunnel(options: [Payload.forgetKey: NSNumber(value: true)])
            for _ in 0..<40 where state == .off { try await Task.sleep(for: .milliseconds(50)) }
            for _ in 0..<100 where state != .off { try await Task.sleep(for: .milliseconds(50)) }
        }
        if let manager { try await manager.removeFromPreferences() }
        manager = nil
        // Also what was left behind. iOS only shows us our own.
        for other in try await NETunnelProviderManager.loadAllFromPreferences() { try await other.removeFromPreferences() }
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

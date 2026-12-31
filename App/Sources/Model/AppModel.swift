import Foundation
import LoopwayCore
import Network
import SwiftUI

@MainActor @Observable
final class AppModel {
    /// What the screens show.
    enum Phase { case off, connecting, waiting, connected }

    let look = Look()
    private let shelf = Shelf()
    private let tunnel: any Tunnel

    private(set) var imported: Import?
    private(set) var facts: [String: ServerFacts] = [:]
    private var factsDate: Date?
    /// The same servers, sorted into cities once instead of at every look.
    private(set) var cities: [City] = []

    private(set) var phase = Phase.off
    private(set) var status: Status?
    private(set) var isInstalled = false
    private(set) var latencies: [String: Double] = [:]
    private var measured = Date.distantPast
    private(set) var isMeasuring = false
    private(set) var log: [LogLine] = []

    var trouble: Trouble?
    /// The result of an import, good or bad.
    var notice: Notice?
    /// Counts up when something was imported, so that the start can go on.
    private(set) var imports = 0

    var hasStarted: Bool { didSet { shelf.save(hasStarted, "started") } }
    private(set) var choice: Choice
    private(set) var settings: TunnelSettings
    private(set) var auto: AutoConnect
    private(set) var favourites: [String]
    private(set) var language: Words.Language
    private var seed: UInt64

    struct City: Identifiable, Equatable {
        var id: String
        var country: String
        var servers: [Server]
    }

    enum Notice: Equatable {
        case imported(servers: Int, skipped: Int)
        case failed(Import.Problem)
        case unreadable
    }

    init() {
        choice = Choice(text: shelf.load("choice", "")) ?? .smart
        settings = shelf.load("settings", TunnelSettings())
        auto = shelf.load("auto", AutoConnect())
        favourites = shelf.load("favourites", [])
        hasStarted = shelf.load("started", false)
        seed = shelf.load("seed", UInt64.random(in: 1...UInt64.max))
        let spoken = Words.Language(rawValue: shelf.load("language", "")) ?? .system
        language = spoken
        Words.use(spoken)
        #if targetEnvironment(simulator)
            tunnel = DemoTunnel()
        #else
            tunnel = RealTunnel()
        #endif
        shelf.save(seed, "seed")
        if let (what, facts, date) = shelf.loadServers() { take(what, facts, date) }
        tunnel.changed = { [weak self] in self?.tunnelChanged() }
        #if targetEnvironment(simulator)
            pose()
        #endif
    }

    // MARK: Life

    /// Runs as long as the app is in front.
    func live() async {
        await tunnel.load()
        if phase == .off { await measure() }
        await refreshFacts()
        while !Task.isCancelled {
            await look(atLog: false)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func tunnelChanged() {
        isInstalled = tunnel.isInstalled
        Task { await look(atLog: false) }
    }

    /// From the tap on connect until the tap on disconnect.
    private var wasWanted = false
    private var isLooking = false
    private var silentSince: Date?
    /// iOS needs a moment after the start before it says anything but "off".
    private var hasBegun = false
    private var wantedAt = Date.distantPast
    private var isExpected: Bool { wasWanted && !hasBegun && Date.now.timeIntervalSince(wantedAt) < 5 }
    /// While the app starts or removes the VPN, iOS may still say "off" or report an end that
    /// was wanted.
    private var isBusy = false

    /// Asks the tunnel how it is. iOS only knows whether the extension runs, which is not the
    /// same as being connected.
    private func look(atLog: Bool) async {
        // One at a time: an old answer must not overwrite a newer one.
        guard !isLooking else { return }
        isLooking = true
        defer { isLooking = false }
        var answer: Status?
        if tunnel.state != .off, case .status(let status) = await tunnel.send(.status) { answer = status }
        // Asked again, because it may have ended while the question was on its way.
        var state = tunnel.state
        if state == .on || state == .starting { hasBegun = true } else { answer = nil }
        if state == .on, answer == nil {
            await tryLoopback()
            await tryVPN()
            // That took a while.
            state = tunnel.state
        } else { (loopback, hasTried, vpn, vpnReason, vpnTried) = (nil, false, nil, "", .distantPast) }
        let new: Phase
        switch state {
        case .off, .stopping: new = phase == .connecting && (isBusy || isExpected) ? .connecting : .off
        case .starting: new = .connecting
        case .on:
            switch answer?.phase {
            case .connected: new = .connected
            case .offline: new = .waiting
            // Without an answer the loopback alone can still be judged: it was just tried.
            case nil where !settings.mode.hasVPN && loopback != nil: new = .connected
            // And so can the VPN.
            case nil where settings.mode.hasVPN && vpn != nil: new = .connected
            default: new = .connecting
            }
        }
        if let answer, !answer.latencies.isEmpty { latencies.merge(answer.latencies) { _, new in new } }
        if new != phase || answer != status {
            withAnimation(new == phase ? Motion.spatial : Motion.slow) { (phase, status) = (new, answer) }
        }
        // It runs, but says nothing. Turning forever would only hide that.
        if state == .on, answer == nil, new != .connected { silentSince = silentSince ?? .now } else { silentSince = nil }
        if let since = silentSince, Date.now.timeIntervalSince(since) > 15, trouble == nil {
            silentSince = nil
            trouble = .silent
        }
        // Going from server to server forever would hide that something is wrong with all.
        if let answer {
            if answer.unanswered < 3 { hasToldNobody = false } else if !hasToldNobody, trouble == nil, wasWanted {
                hasToldNobody = true
                trouble = .nobody
            }
        }
        // It was wanted, and ended by itself.
        if state == .off, wasWanted, !isBusy, !isExpected {
            wasWanted = false
            if let problem = await tunnel.lastProblem() { trouble = .notStarted(problem) }
        }
        // Always, not only while someone looks: when it went wrong, the VPN part is gone and
        // can't be asked anymore. Every start of it counts from one again.
        // Asked even if there was no word about the state: that is when the log is needed most.
        if state == .off {
            lastLine = 0
        } else if case .log(let lines) = await tunnel.send(.log(after: lastLine)), let last = lines.last {
            lastLine = last.id
            tunnelLog += lines
            LogBook.shorten(&tunnelLog, to: 600)
        }
        if atLog { mixLog() }
    }

    /// Both sides in one, by time, with numbers of their own.
    private func mixLog() {
        let all = (tunnel.log.after(0) + tunnelLog).sorted { $0.date < $1.date }.enumerated()
            .map { LogLine(id: $0, date: $1.date, text: $1.text, isError: $1.isError) }
        if all != log { log = all }
    }

    private var tunnelLog: [LogLine] = []
    private var lastLine = 0

    /// Milliseconds, if the app reached itself through the loopback.
    private var loopback: Int?
    private var hasTried = false

    /// Once for each connection, when the VPN part says nothing.
    private func tryLoopback() async {
        guard !hasTried, settings.mode.hasLoopback else { return }
        hasTried = true
        switch await LoopbackCheck.run() {
        case .works(let milliseconds):
            loopback = milliseconds
            tunnel.note("Tried the loopback myself: it works, \(milliseconds) ms", isError: false)
        case .failed(let why): tunnel.note("Tried the loopback myself: \(why)", isError: true)
        }
    }

    private var hasToldNobody = false
    private var vpn: Int?
    private var vpnReason = ""
    private var vpnTried = Date.distantPast

    /// Again and again while the VPN part says nothing: it may connect later, or stop.
    private func tryVPN() async {
        guard settings.mode.hasVPN, Date.now.timeIntervalSince(vpnTried) > (vpn == nil ? 3 : 15) else { return }
        let old = (vpn == nil, vpnReason)
        switch await VPNCheck.run(settings, imported?.identity) {
        case .works(let milliseconds): (vpn, vpnReason) = (milliseconds, "it works, \(milliseconds) ms")
        case .failed(let why): (vpn, vpnReason) = (nil, why)
        }
        if vpn == nil ? old.1 != vpnReason : old.0 { tunnel.note("Tried the VPN myself: \(vpnReason)", isError: vpn == nil) }
        vpnTried = .now
    }

    func followLog() async {
        while !Task.isCancelled {
            // One look can take long when nobody answers. What the app wrote is shown anyway.
            mixLog()
            await look(atLog: true)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    // MARK: Connecting

    var canConnect: Bool { imported != nil || !settings.mode.hasVPN }

    private var payload: Payload {
        // Numbers from another place would choose the wrong city.
        let fresh = Date.now.timeIntervalSince(measured) < 120 ? latencies : [:]
        return Payload(
            identity: imported?.identity, servers: imported?.servers ?? [], facts: facts, settings: settings, choice: choice,
            latencies: fresh, seed: seed)
    }

    func toggle() {
        Task {
            if phase == .off { return await connect() }
            wasWanted = false
            await tunnel.stop()
        }
    }

    func connect() async {
        guard canConnect else { return }
        isBusy = true
        defer { isBusy = false }
        (wasWanted, hasBegun, wantedAt) = (true, false, .now)
        withAnimation(Motion.slow) { phase = .connecting }
        do { try await tunnel.start(payload, auto) } catch {
            wasWanted = false
            withAnimation(Motion.slow) { phase = .off }
            trouble = error as? Trouble ?? .other(error.localizedDescription)
        }
    }

    /// The question iOS asks once.
    func allow() async {
        do { try await tunnel.install(settings, auto) } catch {
            trouble = error as? Trouble ?? .other(error.localizedDescription)
        }
    }

    func choose(_ new: Choice) {
        withAnimation(Motion.spatial) { choice = new }
        shelf.save(new.text, "choice")
        pass()
    }

    func change(_ work: (inout TunnelSettings) -> Void) {
        let old = settings
        withAnimation(Motion.spatial) { work(&settings) }
        guard settings != old else { return }
        shelf.save(settings, "settings")
        // These belong to the VPN as iOS keeps it, not to the running tunnel.
        let isDeeper = old.blocksWithoutVPN != settings.blocksWithoutVPN || old.allowsLocalNetwork != settings.allowsLocalNetwork || old.mode.hasVPN != settings.mode.hasVPN
        if isDeeper, isInstalled { Task { await restart() } } else { pass() }
    }

    /// iOS only looks at some settings when it starts the VPN.
    private func restart() async {
        guard phase != .off else { return saveVPN() }
        guard canConnect else { return await tunnel.stop() }
        isBusy = true
        wasWanted = false
        withAnimation(Motion.slow) { phase = .connecting }
        await tunnel.stop()
        for _ in 0..<60 where tunnel.state != .off { try? await Task.sleep(for: .milliseconds(50)) }
        await connect()
    }

    func change(_ work: (inout AutoConnect) -> Void) {
        let old = auto
        withAnimation(Motion.spatial) { work(&auto) }
        guard auto != old else { return }
        shelf.save(auto, "auto")
        if isInstalled { saveVPN() }
    }

    private func saveVPN() {
        Task { do { try await tunnel.install(settings, auto) } catch { trouble = error as? Trouble } }
    }

    /// Tells the running tunnel. Also saves its copy, for the next time iOS starts it.
    private func pass() {
        guard phase != .off else { return }
        let payload = payload
        Task {
            _ = await tunnel.send(.apply(payload))
            await look(atLog: false)
        }
    }

    // MARK: Servers

    func isFavourite(_ choice: Choice) -> Bool { favourites.contains(choice.text) }

    func toggleFavourite(_ choice: Choice) {
        withAnimation(Motion.spatial) {
            if let place = favourites.firstIndex(of: choice.text) { favourites.remove(at: place) } else { favourites.append(choice.text) }
        }
        shelf.save(favourites, "favourites")
    }

    private func take(_ what: Import, _ facts: [String: ServerFacts], _ date: Date?) {
        (imported, self.facts, factsDate) = (what, facts, date)
        cities = Dictionary(grouping: what.servers, by: \.city)
            .map { City(id: $0.key, country: String($0.key.prefix(2)), servers: $0.value) }
            .sorted { $0.id < $1.id }
    }

    func add(_ urls: [URL]) async {
        // Read and unpacked away from the screen.
        let result = await Task.detached { () -> Result<Import, Import.Problem>? in
            var files: [(name: String, data: Data)] = []
            for url in urls.prefix(1000) {
                let isOpen = url.startAccessingSecurityScopedResource()
                defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 32 << 20,
                    let data = try? Data(contentsOf: url)
                else { return nil }
                files.append((url.lastPathComponent, data))
                // The picker and the share sheet leave a copy with us. It holds the key, so it
                // goes at once. Files that lie elsewhere are never touched.
                if url.path.contains("/Documents/Inbox/") || url.path.contains("-Inbox/") { try? FileManager.default.removeItem(at: url) }
            }
            do throws(Import.Problem) { return .success(try Import.read(files)) } catch { return .failure(error) }
        }.value
        switch result {
        case nil: notice = .unreadable
        case .failure(let problem): notice = .failed(problem)
        case .success(let new): keep(new)
        }
    }

    private func keep(_ new: Import) {
        let all = new.added(to: imported)
        do { try shelf.save(all, facts: facts, date: factsDate) } catch {
            trouble = error as? Trouble ?? .other(error.localizedDescription)
            return
        }
        withAnimation(Motion.spatial) { take(all, facts, factsDate) }
        // A choice that no longer exists would never connect.
        if Selection(servers: all.servers).queue(for: choice, latencies: [:]).isEmpty { choose(.smart) }
        notice = .imported(servers: all.servers.count, skipped: new.skipped)
        imports += 1
        pass()
        Task {
            await refreshFacts()
            await measure()
        }
    }

    /// Times for the cities people are likely to want. While connected, the tunnel measures
    /// by itself: what the app sends would go through it.
    func measure() async {
        guard let imported, settings.mode.hasVPN, !isMeasuring else { return }
        guard phase == .off else {
            _ = await tunnel.send(.measure)
            return
        }
        guard Date.now.timeIntervalSince(measured) > 60 else { return }
        #if targetEnvironment(simulator)
            measured = .now
            withAnimation(Motion.spatial) { latencies = Demo.latencies }
        #else
            isMeasuring = true
            defer { isMeasuring = false }
            let selection = Selection(servers: imported.servers, facts: facts)
            var codes = selection.cities(for: choice)
            for code in [Choice.smart, .country("ca"), .country("us")].flatMap(selection.cities) where !codes.contains(code) { codes.append(code) }
            let targets = codes.compactMap { city in selection.probe(for: city).map { Probe.Target(city: city, host: $0.host) } }
            let result = await Probe.measure(targets, over: nil)
            guard phase == .off, !result.isEmpty else { return }
            measured = .now
            withAnimation(Motion.spatial) { latencies = result }
        #endif
    }

    /// Mullvad's public list, at most twice a day. Nothing about the user is in the request.
    private func refreshFacts() async {
        guard let imported, settings.mode.hasVPN, Date.now.timeIntervalSince(factsDate ?? .distantPast) > 43200 else { return }
        #if !targetEnvironment(simulator)
            let quiet = URLSessionConfiguration.ephemeral
            quiet.httpCookieStorage = nil
            quiet.timeoutIntervalForRequest = 15
            guard let (data, response) = try? await URLSession(configuration: quiet).data(from: URL(string: ServerList.address)!),
                (response as? HTTPURLResponse)?.statusCode == 200, let new = ServerList.read(data)
            else { return }
            (facts, factsDate) = (new, .now)
            try? shelf.save(imported, facts: facts, date: factsDate)
        #endif
    }

    // MARK: Other

    func speak(_ new: Words.Language) {
        language = new
        shelf.save(new.rawValue, "language")
        Words.use(new)
    }

    func deleteAll() async {
        wasWanted = false
        isBusy = true
        defer { isBusy = false }
        do {
            try await tunnel.remove()
            try shelf.deleteAll()
        } catch {
            // Saying "deleted" when it isn't would be the worst answer.
            trouble = error as? Trouble ?? .other(error.localizedDescription)
            return
        }
        withAnimation(Motion.slow) {
            (imported, facts, factsDate, cities, latencies, log) = (nil, [:], nil, [], [:], [])
            tunnelLog = []
            (choice, settings, auto, favourites, status, phase) = (.smart, TunnelSettings(), AutoConnect(), [], nil, .off)
            (measured, hasStarted) = (.distantPast, false)
        }
    }

    #if targetEnvironment(simulator)
        /// For pictures: `-state connected -mode dark -language fr -color rose`.
        private func pose() {
            let wanted = UserDefaults.standard
            if let mode = wanted.string(forKey: "mode").flatMap(Look.Mode.init) { look.mode = mode }
            if let color = wanted.string(forKey: "color").flatMap(ColorChoice.init) { look.color = color }
            if let language = wanted.string(forKey: "language").flatMap(Words.Language.init) { speak(language) }
            look.isBlack = wanted.bool(forKey: "black")
            guard let state = wanted.string(forKey: "state"), let demo = tunnel as? DemoTunnel else { return }
            (choice, settings, favourites, auto) = (.smart, TunnelSettings(), ["city:ca-mtr", "server:us-lax-wg-002"], AutoConnect())
            if state == "welcome" {
                (imported, cities, hasStarted) = (nil, [], false)
                return
            }
            take(Demo.made, Demo.facts, .now)
            hasStarted = state != "step2" && state != "step3"
            (latencies, measured) = (Demo.latencies, .now)
            switch state {
            case "step3": Task { try? await demo.install(settings, auto) }
            case "connecting":
                demo.isStuck = true
                demo.begin(payload, since: .now)
            case "connected": demo.begin(payload, since: .now.addingTimeInterval(-4322))
            case "loopback":
                settings.mode = .loopbackOnly
                demo.begin(payload, since: .now.addingTimeInterval(-752))
            case "noEntitlement": trouble = .noEntitlement
            case "noExtension": trouble = .noExtension
            default: break
            }
        }

        /// What a file picker would bring, for trying the start in the simulator.
        func addDemo() { keep(Demo.made) }
    #endif
}

import Foundation
import LoopwayCore
import Network
import WireGuardKit

/// Chooses a server, watches it, and moves on when it stops answering or another city is
/// clearly better. The decisions themselves are in LoopwayCore, where they are tested.
actor Engine {
    private let backend: Backend
    private let log: Log
    private let tell: @Sendable (ServerNews, String) -> Void

    private var payload: Payload?
    /// What `queue` and `current` were chosen from. While a new choice is measured, the files may
    /// have changed already, and a server's place in the list of keys is somebody else's then.
    private var source: Payload?
    private var queue: [Selection.Candidate] = []
    private var current: Selection.Candidate?
    private var phase = Status.Phase.choosing
    private var since: Date?
    private var latencies: [String: Double] = [:]
    private var turned: Int64 = 0
    /// Servers in a row that gave no answer.
    private var unanswered = 0
    /// How often in a row a city was tried again, because nobody else answered either.
    private var repeats = 0
    private static let mostRepeats = 2
    /// True if the last measurement brought no answer from anyone.
    private var isQuiet = false
    /// The files whose user name and password a server didn't take. They aren't tried again, because
    /// some servers lock an account after a few times.
    private var refused: Set<SecretKey> = []
    /// None is left that could be tried.
    private var isRefused = false
    /// How often WireGuard had no numbers.
    private var missing = 0

    private var health = HealthRule(at: .now)
    private var switching = SwitchRule()
    private var news = NewsRule()
    private var traffic: (date: Date, bytes: Int64)?
    private var isBusy = false

    private var paths: Task<Void, Never>?
    private var watch: Task<Void, Never>?
    private var nap: Task<Void, Never>?
    private var isOnline = true
    private var interface: NWInterface?
    private var network = ""

    private var nextMeasurement = Date.distantFuture
    private var measuring: Task<Bool, Never>?
    private var lastMeasured: Date?
    /// The network changed since `latencies` were measured.
    private var isOutdated = false
    /// Someone looks at the list of servers, so it is worth measuring more than one city.
    private var isAsked = false

    /// Counts up with everything that chooses a server. Whoever waited in between can see
    /// that someone else decided meanwhile.
    private var attempt = 0
    /// Counts up with every server that is tried, also when it is the same one again.
    private var tries = 0
    /// Counts up with every change of the settings.
    private var wave = 0
    /// When a change that went wrong is tried again.
    private var nextTry = Date.distantPast
    /// Counts up with every change of the network.
    private var networks = 0
    /// Counts up when the same address is called another way, like in a network with IPv6 alone.
    private var detours = 0
    private var isStopped = false

    /// What the adapter runs, or should run. Not the settings themselves: another DNS picked
    /// while the VPN's own answers changes nothing.
    private struct Wish: Equatable {
        var plan: NetworkPlan
        var hasLoopback: Bool
        var identity: Identity?
        var server: Server?
        var tries: Int
        /// For a server whose file only has a name. It may be somewhere else in another network.
        var network: Int
        var detours: Int
    }

    /// Nothing while it changes, and after that went wrong.
    private var done: Wish?
    private var change: Task<Void, any Error>?
    /// True once the adapter was started.
    private var isRunning = false

    /// What the names of servers stood for when they were last looked up. If the DNS of a new
    /// network doesn't answer, the old address is better than none.
    private var addresses: [String: String] = [:]
    /// The address of a name where nobody answered. A name can have several.
    private var silent: [String: String] = [:]
    /// Where WireGuard looks for the server now.
    private var address: String?
    /// Nobody knows where the server is, so nobody can answer.
    private var isLost = false
    private var finding: Task<HostNames.Answer, Never>?

    init(backend: Backend, log: Log, tell: @escaping @Sendable (ServerNews, String) -> Void = { _, _ in }) {
        (self.backend, self.log, self.tell) = (backend, log, tell)
    }

    // MARK: From the app and iOS

    func start(_ payload: Payload) async throws {
        isStopped = false
        self.payload = payload
        latencies = payload.latencies
        followNetwork()
        do { try await connect() } catch let error as Carrier.Problem where isRunning && !queue.isEmpty {
            // The tunnel is there, and the others have files of their own. `bringAgain` moves on.
            log.add("Could not use \(current?.server.id ?? "a server"): \(error)", isError: true)
        } catch {
            paths?.cancel()
            throw error
        }
        // It may have been stopped before it was up.
        guard !isStopped else { throw CancellationError() }
        startWatching()
    }

    func stop() async {
        isStopped = true
        watch?.cancel()
        paths?.cancel()
        nap?.cancel()
        (watch, paths, current, since) = (nil, nil, nil, nil)
        // Whoever still waits for a measurement must not start it again.
        attempt += 1
        finding?.cancel()
        // And a start that is on its way must not come after the end.
        if let change { _ = await change.result }
        await backend.stop()
        (isRunning, done, address, isLost) = (false, nil, nil, false)
    }

    /// New settings or another choice while the VPN runs.
    func apply(_ new: Payload) async throws {
        guard let old = payload, !isStopped else { return }
        payload = new
        if old.servers != new.servers {
            // Other files can have other servers in the same cities.
            let known = new.sameCities(as: old)
            latencies = latencies.filter { known.contains($0.key) }
        }
        // Its own numbers are newer than what the app remembers.
        latencies.merge(new.latencies) { own, _ in own }
        if let position = new.position, position.isUsable(), position.isFar(from: old.position) {
            nextMeasurement = min(nextMeasurement, MeasureRule.next(after: lastMeasured, at: .now))
            nap?.cancel()
        }
        // Still starting: the start takes the new wish along. Two at once would let iOS say
        // "connected" with nothing behind it.
        guard isRunning || change != nil else { return }
        guard isSame(old, new) else { return try await connect() }
        // Only DNS, routes or the loopback: the server stays.
        guard old.settings != new.settings else { return }
        // Someone who tries a few switches gets one change, or none if all is as before.
        wave += 1
        let mine = wave
        try? await Task.sleep(for: .milliseconds(500))
        guard mine == wave, !isStopped, let wish, wish != done else { return }
        log.add(new.settings.mode.hasVPN ? "New settings" : what(new.settings))
        try await settle()
    }

    /// The same for choosing a server.
    private func isSame(_ old: Payload, _ new: Payload) -> Bool {
        // Without a VPN nobody chooses one, whatever comes with a new file.
        if !old.settings.mode.hasVPN, !new.settings.mode.hasVPN { return true }
        return old.choice == new.choice && old.identity == new.identity && old.identities == new.identities && old.servers == new.servers
            && old.settings.mode.hasVPN == new.settings.mode.hasVPN
    }

    /// The list of servers is open.
    func measureNow() {
        isAsked = true
        nextMeasurement = min(nextMeasurement, MeasureRule.next(after: lastMeasured, at: .now))
        nap?.cancel()
    }

    /// The user wants the best server from where the phone is now. Measuring can take longer
    /// than the app waits for an answer, so this answers at once. The app sees the end by the
    /// new numbers.
    func refresh(_ new: Payload) async throws {
        guard let old = payload, !isStopped else { return }
        payload = new
        // Numbers from another place say nothing.
        latencies = [:]
        isAsked = true
        guard isRunning || change != nil else { return }
        Task { await lookAgain(insteadOf: old) }
    }

    private func lookAgain(insteadOf old: Payload) async {
        guard let new = payload else { return }
        do {
            // That chooses anyway.
            guard isSame(old, new) else { return try await connect() }
            if old.settings != new.settings { try await settle() }
            guard new.settings.mode.hasVPN else { return }
            let mine = attempt
            let isNew = await measure()
            // While it is choosing, whoever does that takes the new numbers.
            guard isNew, mine == attempt, phase != .choosing, let payload, let current else { return }
            switch payload.choice {
            case .city, .server: return
            case .smart, .country: break
            }
            guard let city = RefreshRule.city(current: current.server.city, latencies: comparable) else {
                return log.add("Looked again: \(Places.name(current.server.city)) stays")
            }
            // Asked for in the app, which shows what came of it.
            news.forget()
            log.add("Looked again. Changing: \(compared(city, current.server.city))")
            switching.switched(at: .now)
            try await take(selection.queue(for: payload.choice, latencies: latencies, seed: payload.seed))
        } catch is CancellationError {} catch { log.add("Could not look for a better server: \(error)", isError: true) }
    }

    /// Answers from what is known. It never waits for WireGuard: if that hangs, the app has to
    /// hear about it.
    func status() -> Status {
        Status(
            phase: isOnline || payload?.settings.mode.way == .loopback ? phase : .offline,
            mode: payload?.settings.mode ?? .vpnAndLoopback, server: current?.server.id, reason: current?.reason,
            latency: current.flatMap { latencies[$0.server.city] }, since: since, latencies: latencies, turned: turned, unanswered: unanswered,
            isRefused: isRefused ? true : nil)
    }

    // MARK: Connecting

    private func connect() async throws {
        guard let payload, !isStopped else { throw CancellationError() }
        attempt += 1
        // Whoever chose something else hears of it again if nobody answers there either.
        (unanswered, repeats) = (0, 0)
        (refused, isRefused) = ([], false)
        news.forget()
        let mine = attempt
        if payload.settings.mode.hasVPN { (phase, since) = (.choosing, nil) }
        // The wish and the place may change while it measures. Cities that didn't answer won't
        // answer a second time, though.
        var asked: Set<String> = []
        while let missing = unmeasured, !missing.isSubset(of: asked) {
            asked.formUnion(missing)
            let servers = self.payload?.servers
            await measure()
            guard !isStopped else { throw CancellationError() }
            guard mine == attempt else { return }
            // Other files came meanwhile, and nobody asked their servers yet.
            if self.payload?.servers != servers { asked = [] }
        }
        guard let now = self.payload else { return }
        guard now.settings.mode.hasVPN else {
            (queue, current) = ([], nil)
            try await settle()
            guard mine == attempt else { return }
            (phase, since) = (.connected, .now)
            nextMeasurement = .distantFuture
            return log.add(what(now.settings))
        }
        switching.connected(at: .now)
        try await take(selection.queue(for: now.choice, latencies: isOutdated ? [:] : latencies, seed: now.seed))
    }

    /// The cities to measure before a server can be chosen, if any.
    private var unmeasured: Set<String>? {
        guard let payload, payload.settings.mode.hasVPN else { return nil }
        switch payload.choice {
        // Nothing to compare: connect at once and measure afterwards.
        case .city, .server: return nil
        case .smart, .country:
            let missing = selection.cities(for: payload.choice).filter { isOutdated || latencies[$0] == nil }
            return missing.isEmpty ? nil : Set(missing)
        }
    }

    /// For the log. A typed server stays out of it: it may stand at home, or have a name in it.
    private func what(_ settings: TunnelSettings) -> String {
        guard settings.mode.way == .dns else { return "Loopback only" }
        let who = if case .typed = settings.dns.alone { "a server of your own" } else { settings.dns.alone.name }
        return "DNS only, asking \(who)\(settings.mode.hasLoopback ? ", with the loopback" : "")"
    }

    /// Nothing as long as no server was chosen for the VPN: whoever chooses one brings it.
    private var wish: Wish? {
        guard let settings = payload?.settings else { return nil }
        let server = settings.mode.hasVPN ? current?.server : nil
        guard server != nil || !settings.mode.hasVPN else { return nil }
        let identity = server.flatMap { source?.identity(for: $0) }
        return Wish(
            plan: NetworkPlan(settings: settings, identity: identity), hasLoopback: settings.mode.hasLoopback,
            identity: identity, server: server, tries: tries, network: server.map { HostNames.isName($0.host) } == true ? networks : 0,
            detours: detours)
    }

    /// Lets the adapter run what is wished for. One change at a time, and each takes the wish
    /// as it is when its turn comes. So the newest wins, in whatever order they came.
    private func settle() async throws {
        while !isStopped {
            // The task clears `change` itself, or this would turn around forever.
            if let change {
                _ = await change.result
                continue
            }
            guard let wish, wish != done else { return }
            let mine = Task { try await bring() }
            change = mine
            try await mine.value
        }
        throw CancellationError()
    }

    private func bring() async throws {
        defer { change = nil }
        guard let wish, !isStopped else { throw CancellationError() }
        var new = wish.server?.host
        if let server = wish.server, isRefused || HostNames.isName(server.host) {
            // Before anything changes: at the start the tunnel isn't there yet, and later the
            // server before it still works.
            // A server that refused the login stays where it is: somewhere else it would be tried once more.
            new = isRefused ? address : await find(server)
            guard !isStopped else { throw CancellationError() }
            // That took a while. If something else is wanted now, `settle` comes again.
            guard wish == self.wish else { return }
            // Another network, but the same address: the adapter has done its part already.
            if var before = done, new == address {
                before.network = wish.network
                if before == wish {
                    done = wish
                    return
                }
            }
        }
        guard let payload else { throw CancellationError() }
        // What runs is unknown until it is done.
        let isAgain = done == nil
        done = nil
        if isRunning {
            try await backend.update(payload.settings, wish.identity, server: wish.server, address: new)
        } else {
            do { try await backend.start(payload.settings, wish.identity, server: wish.server, address: new) } catch Carrier.Problem.refused(let why) {
                // Only the connection is missing.
                isRunning = true
                throw Carrier.Problem.refused(why)
            }
            isRunning = true
        }
        (done, address, isLost) = (wish, new, wish.server != nil && new == nil)
        // Whoever chose it may have given up when it went wrong the first time. The time a server
        // gets counts from now, and without a VPN there is none to wait for.
        if isAgain { health = newHealth }
        if wish.server == nil, phase != .connected { (phase, since) = (.connected, .now) }
    }

    /// Where the server is, or nothing if nobody knows.
    private func find(_ server: Server) async -> String? {
        let known = addresses[server.host]
        // The question comes again with the network.
        guard isOnline else { return known }
        let way = interface
        let mine = Task { [bad = silent[server.host]] in
            var way = way
            if way == nil { way = await Probe.wayOut() }
            return await HostNames.address(of: server.host, over: way, without: bad)
        }
        finding = mine
        let answer = await mine.value
        guard !mine.isCancelled else { return known }
        finding = nil
        switch answer {
        case .address(let new):
            addresses[server.host] = new
            return new
        case .none, .silence:
            let why = answer == .none ? "there is no address for its name" : "no DNS server of this network answered"
            log.add("\(server.id) wasn't found: \(why)\(known == nil ? "" : ". Trying the address from before")", isError: true)
            return known
        }
    }

    private var selection: Selection {
        let servers = payload?.usable ?? []
        let open = refused.isEmpty ? servers : servers.filter { server in payload?.identity(for: server).map { !refused.contains($0.key) } == true }
        return Selection(servers: open, facts: payload?.facts ?? [:], position: payload?.position)
    }

    /// `isRest`: those that were left the last time, and not chosen from what is there now.
    private func take(_ candidates: [Selection.Candidate], isRest: Bool = false) async throws {
        guard let first = candidates.first else { throw Backend.Problem.badConfiguration }
        if !isRest { source = payload }
        attempt += 1
        tries += 1
        let mine = attempt
        queue = Array(candidates.dropFirst())
        current = first
        (phase, since) = (.connecting, nil)
        (traffic, isBusy) = (nil, false)
        // Also if the change below goes wrong: the old one says nothing about this server.
        health = newHealth
        // A name that is being looked up for somebody else would only hold this up.
        finding?.cancel()
        log.add(selection.note(for: first))
        if let identity = source?.identity(for: first.server), payload?.settings.mode.hasVPN == true {
            if !identity.takesInternet {
                log.add("Its file names some networks. Everything else goes around the VPN")
            } else if identity.openVPN == nil, identity.dns.isEmpty, !identity.hasFilters, payload?.settings.dns.isOverriding != true {
                log.add("Its file names no DNS server, so Quad9 answers")
            }
        }
        try await settle()
        guard mine == attempt else { return }
        // The wait for iOS doesn't count against the server.
        health = newHealth
        // What the app measured, or what was measured a while ago, is checked soon. So is the only
        // look at the start, which can be an odd one. Then a bad choice doesn't last.
        let isFresh = !switching.isEarly(at: .now) && lastMeasured.map { abs($0.timeIntervalSinceNow) < 60 } ?? false
        nap?.cancel()
        nextMeasurement = .now + (isFresh && latencies[first.server.city] != nil ? 600 : 4)
    }

    private var newHealth: HealthRule {
        HealthRule(at: .now, isSteady: current.flatMap { source?.identity(for: $0.server) }?.openVPN != nil)
    }

    /// The server is there, but not for this user name and this password.
    private func turnedAway() async {
        guard let old = current, let payload, let key = source?.identity(for: old.server)?.key else { return }
        log.add("\(old.server.id) didn't take the user name or the password", isError: true)
        refused.insert(key)
        since = nil
        let others = selection.queue(for: payload.choice, latencies: latencies, seed: payload.seed)
        guard !others.isEmpty else {
            (phase, isRefused) = (.connecting, true)
            return log.add("It is the only one that fits, so nothing is tried until someone types them again", isError: true)
        }
        do { try await take(others) } catch is CancellationError {} catch { log.add("Could not change the server: \(error)", isError: true) }
    }

    /// The server ended the connection because nobody used it.
    private func beginAgain(_ same: Selection.Candidate) async {
        do { try await take([same] + queue, isRest: true) } catch is CancellationError {} catch { log.add("Could not connect again: \(error)", isError: true) }
    }

    /// `cause` is what is told about it later.
    private func moveOn(_ cause: ServerNews.Cause? = .silent) async {
        guard let old = current else { return }
        unanswered += 1
        if !isLost { log.add("\(old.server.id) doesn't answer", isError: true) }
        // An address that was looked up may be the wrong one of several, or an old one.
        if let address, done?.server == old.server, HostNames.isName(old.server.host) { silent[old.server.host] = address }
        // One that never connected is not a server the phone was on.
        if since != nil { news.leaves(stop(old.server), cause) }
        since = nil
        let mine = attempt
        var isFresh = false
        do {
            // Another server of the same city is tried first. After that it is the city's fault, or
            // nothing gets through at all right now. Then another city would be no better, and the
            // phone would be stuck with a slower one when the network is back.
            if queue.first?.server.city != old.server.city {
                let before = latencies
                var isNew = false
                if !before.isEmpty, repeats < Self.mostRepeats {
                    await measure()
                    guard mine == attempt, !isStopped, let payload else { return }
                    if isQuiet {
                        repeats += 1
                        log.add("Nobody else answers either, so it looks like the network. Staying with \(Places.name(old.server.city)) for now")
                        latencies = before
                        let trusted = before.filter { switching.trusts($0.key, at: .now) }
                        return try await take(selection.queue(for: payload.choice, latencies: trusted, seed: payload.seed))
                    }
                    isNew = true
                }
                // It may still answer pings. Going back at once would only end here again.
                switching.failed(old.server.city, isSilent: latencies[old.server.city] == nil, at: .now)
                latencies[old.server.city] = nil
                // Those that are left were put in order when this city was chosen, maybe hours ago.
                if isNew, let fresh = freshQueue() { (queue, isFresh) = (fresh, true) }
            } else {
                switching.switched(at: .now)
            }
            if !queue.isEmpty {
                let next = queue.map { Selection.Candidate(server: $0.server, reason: .instead(of: old.server.id)) }
                try await take(next, isRest: !isFresh)
            } else {
                // Everyone was tried. Look at the world again, and don't hurry.
                phase = .choosing
                try await Task.sleep(for: .seconds(5))
                guard mine == attempt else { return }
                latencies = [:]
                await measure()
                guard mine == attempt, let payload else { return }
                try await take(selection.queue(for: payload.choice, latencies: latencies, seed: payload.seed))
            }
        } catch is CancellationError {} catch {
            log.add("Could not change the server: \(error)", isError: true)
        }
    }

    /// The cities by the numbers of now. Nothing if none is left that answers and may connect: then
    /// the rest of the old order has its turn.
    private func freshQueue() -> [Selection.Candidate]? {
        guard let payload else { return nil }
        switch payload.choice {
        case .city, .server: return nil
        case .smart, .country: break
        }
        let trusted = comparable.filter { switching.trusts($0.key, at: .now) }
        return trusted.isEmpty ? nil : selection.queue(for: payload.choice, latencies: trusted, seed: payload.seed)
    }

    // MARK: Watching

    private func startWatching() {
        watch?.cancel()
        watch = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                guard let pause = await self?.look(ticks) else { return }
                ticks += 1
                await self?.rest(pause)
            }
        }
    }

    /// The pause between two looks. While connected it is long, so whoever changes something
    /// ends it. Otherwise "connected" would come seconds too late.
    private func rest(_ pause: Duration) async {
        guard !isStopped else { return }
        let mine = Task { _ = try? await Task.sleep(for: pause) }
        nap = mine
        await mine.value
    }

    /// One look at the tunnel. Answers how long to wait for the next one.
    private func look(_ tick: Int) async -> Duration {
        #if DEBUG
            if tick % 12 == 0 { log.add(String(format: "Memory: %.1f MB", Memory.used)) }
        #endif
        // What WireGuard says now is still about the server before.
        guard change == nil else { return .seconds(1) }
        guard !isRunning || done != nil else { return await bringAgain() }
        // Not `tries`: while another profile measures, none of its servers was tried yet. Going on here
        // would take the next server of the old one, and the new one would be forgotten.
        let before = attempt
        let answer = await backend.statistics()
        guard change == nil, attempt == before else { return .seconds(1) }
        guard let statistics = answer else {
            missing += 1
            if isOnline, payload?.settings.mode.hasVPN == true, phase != .choosing, missing >= 6 {
                missing = 0
                log.add("WireGuard isn't running, starting it again", isError: true)
                // That says nothing about the server.
                await moveOn(nil)
            }
            return .seconds(2)
        }
        missing = 0
        turned = statistics.turnedAround
        if tick == 5 { log.add(String(format: "Memory: %.1f MB", Memory.used)) }
        guard payload?.settings.mode.hasVPN == true, let current else { return .seconds(2) }
        let now = Date.now
        let bytes = statistics.received + statistics.sent
        if let traffic, bytes >= traffic.bytes, now > traffic.date {
            isBusy = Double(bytes - traffic.bytes) / now.timeIntervalSince(traffic.date) > 100_000
        }
        traffic = (now, bytes)

        guard phase != .choosing, !isRefused else { return .seconds(1) }
        let ending = await backend.ending()
        guard change == nil, attempt == before else { return .seconds(1) }
        if let ending {
            guard isOnline else { return .seconds(1) }
            switch ending {
            case .login: await turnedAway()
            case .idle: await beginAgain(current)
            case .other: await moveOn()
            }
            return .seconds(1)
        }
        if isLost {
            if isOnline { await moveOn() }
            return .seconds(1)
        }
        // WireGuard's own adapter does this itself.
        if phase == .connecting, isOnline, await backend.isElsewhere() {
            guard change == nil, attempt == before else { return .seconds(1) }
            detours += 1
            log.add("This network needs another address for the server")
            try? await settle()
            health = newHealth
            return .seconds(1)
        }
        switch health.check(
            received: statistics.received, sent: statistics.sent, handshake: statistics.handshake, isOnline: isOnline, at: now)
        {
        case .waiting: break
        case .healthy:
            // WireGuard was started again, for example after airplane mode, and nobody answered it yet.
            if phase == .connected, statistics.handshake == 0 { phase = .connecting }
            if phase != .connected, isOnline, statistics.handshake > 0 {
                phase = .connected
                since = since ?? now
                (unanswered, repeats) = (0, 0)
                silent[current.server.host] = nil
                log.add("Connected to \(current.server.id)")
                // A time from the network before isn't its time here.
                let here = isOutdated ? .init(current.server, nil) : stop(current.server)
                if let told = news.arrives(at: here, isTold: payload?.news != nil, now: now), let language = payload?.news {
                    tell(told, language)
                }
            }
        case .dead: await moveOn()
        }
        if phase == .connected, isOnline, now >= nextMeasurement, measuring == nil { await compare() }
        return .seconds(phase == .connected ? max(1, min(5, nextMeasurement.timeIntervalSinceNow)) : 1)
    }

    /// iOS or WireGuard didn't take the last change. Until they do, all numbers are about the
    /// server before, and would say that this one is connected.
    private func bringAgain() async -> Duration {
        guard Date.now >= nextTry else { return .seconds(1) }
        nextTry = .now + 10
        let mine = attempt
        do {
            try await settle()
            log.add("The change worked now")
        } catch is CancellationError {} catch where (error is Backend.Problem || error is Carrier.Problem) && phase != .choosing && mine == attempt { await moveOn() } catch {
            log.add("The change still doesn't work: \(error)", isError: true)
        }
        return .seconds(1)
    }

    /// Measures again, and changes the city if that is clearly worth it.
    private func compare() async {
        let mine = attempt
        // Without new numbers the old ones would count as another round.
        guard await measure(), mine == attempt, let payload, let current, phase == .connected else { return }
        switch payload.choice {
        case .city, .server: return
        case .smart, .country: break
        }
        let own = current.server.city
        let city = switching.round(current: own, latencies: comparable, isBusy: isBusy, at: .now)
        nextMeasurement = .now + switching.wait(at: .now)
        guard let city else { return }
        log.add("Changing: \(compared(city, own)), several times in a row")
        news.leaves(stop(current.server), .faster, to: city)
        switching.switched(at: .now)
        do {
            // Cities that answer pings but didn't connect come last.
            let trusted = latencies.filter { switching.trusts($0.key, at: .now) }
            try await take(selection.queue(for: payload.choice, latencies: trusted, seed: payload.seed))
        } catch is CancellationError {} catch { log.add("Could not change the city: \(error)", isError: true) }
    }

    private func stop(_ server: Server) -> ServerNews.Stop { .init(server, latencies[server.city]) }

    /// "Los Angeles 12 ms, San Jose 31 ms", for the log.
    private func compared(_ new: String, _ old: String) -> String {
        [new, old].map { city in "\(Places.name(city)) \(latencies[city].map { "\(Selection.shown($0)) ms" } ?? "not measured")" }.joined(separator: ", ")
    }

    // MARK: Measuring

    /// The numbers that fit the choice. The app also sends some of other countries.
    private var comparable: [String: Double] {
        guard let payload else { return [:] }
        let cities = selection.cities(for: payload.choice) + [current?.server.city].compactMap(\.self)
        return latencies.filter { cities.contains($0.key) }
    }

    /// One at a time. Whoever comes later may ask from another place or about other cities, so
    /// for them it starts again. Answers whether there are new numbers.
    @discardableResult private func measure() async -> Bool {
        // The task clears `measuring` itself, or this would turn around forever.
        while let measuring { _ = await measuring.value }
        guard !isStopped else { return false }
        let mine = Task { await measureAll() }
        measuring = mine
        return await mine.value
    }

    private func measureAll() async -> Bool {
        defer { measuring = nil }
        guard let payload else { return false }
        nextMeasurement = .now + 600
        let selection = selection
        var cities = selection.cities(for: payload.choice)
        // For a fixed choice that is only one, but the list shows more.
        if isAsked { cities += selection.cities(for: .smart).filter { cities.count == 1 && !cities.contains($0) } }
        // The own city always, or there would be nothing to compare with. Not while the server is still
        // one of the files before: others may be there in the same city.
        let own = current?.server
        let isOwn = payload.servers.contains { $0.city == own?.city && $0.host == own?.host }
        if isOwn, let city = own?.city, !cities.contains(city) { cities.append(city) }
        isAsked = false
        let targets = cities.compactMap { city -> Probe.Target? in
            let server = isOwn && own?.city == city ? own : selection.probe(for: city)
            return server.flatMap { $0.isHere ? nil : Probe.Target(city: city, host: $0.host) }
        }
        let before = network
        var way = interface
        if way == nil { way = await Probe.wayOut() }
        var result = await Probe.measure(targets, over: way)
        if let now = self.payload, now.servers != payload.servers {
            // Other files came meanwhile, and these numbers are about the servers before.
            let known = now.sameCities(as: payload)
            result = result.filter { known.contains($0.key) }
            if result.isEmpty { return false }
        }
        lastMeasured = .now
        // No answer from anyone says more about the network than about the cities.
        isQuiet = result.isEmpty
        if isQuiet {
            nextMeasurement = min(nextMeasurement, .now + 60)
            log.add("Nobody answered the measurement")
            return false
        }
        // In the beginning the network has no name yet.
        isOutdated = network != before && !before.isEmpty
        latencies = result
        log.add("Measured " + result.sorted { $0.value < $1.value }.map { "\($0.key) \(Selection.shown($0.value)) ms" }.joined(separator: ", "))
        // After a change of the network the next round is already planned.
        return !isOutdated
    }

    private func followNetwork() {
        paths?.cancel()
        paths = Task { [weak self] in
            for await path in NWPathMonitor() { await self?.changed(to: path) }
        }
    }

    private func changed(to path: NWPath) async {
        let before = isOnline
        isOnline = path.status != .unsatisfied
        interface = Probe.physicalInterface(of: path)
        let new = "\(interface?.name ?? "none") \(path.gateways)"
        // At the very start the connection is made over this one anyway.
        if before != isOnline || new != network, !network.isEmpty || !isOnline { await backend.network(isOnline: isOnline) }
        guard new != network else { return }
        // Old numbers are from another place. Wait a moment until the new network is ready.
        if !network.isEmpty {
            log.add("The network changed")
            isOutdated = true
            if isOnline {
                nextMeasurement = .now + 5
                // A name may stand for something else here, and an address made up by the network
                // before works nowhere else.
                networks += 1
                if isRunning, let wish, wish != done { Task { try? await settle() } }
            }
        }
        network = new
    }
}

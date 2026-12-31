import Foundation
import LoopwayCore
import Network
import WireGuardKit

/// Chooses a server, watches it, and moves on when it stops answering or another city is
/// clearly better. The decisions themselves are in LoopwayCore, where they are tested.
actor Engine {
    private let backend: Backend
    private let log: Log

    private var payload: Payload?
    private var queue: [Selection.Candidate] = []
    private var current: Selection.Candidate?
    private var phase = Status.Phase.choosing
    private var since: Date?
    private var latencies: [String: Double] = [:]
    private var turned: Int64 = 0
    /// Servers in a row that gave no answer.
    private var unanswered = 0
    /// How often WireGuard had no numbers.
    private var missing = 0

    private var health = HealthRule(at: .now)
    private var switching = SwitchRule()
    private var traffic: (date: Date, bytes: Int64)?
    private var isBusy = false

    private var paths: Task<Void, Never>?
    private var watch: Task<Void, Never>?
    private var isOnline = true
    private var interface: NWInterface?
    private var network = ""
    private var nextMeasurement = Date.distantFuture
    private var isMeasuring = false
    /// Counts up with everything that chooses a server. Whoever waited in between can see
    /// that someone else decided meanwhile.
    private var attempt = 0
    /// True from the moment the adapter is told to start.
    private var isRunning = false

    init(backend: Backend, log: Log) {
        self.backend = backend
        self.log = log
    }

    // MARK: From the app and iOS

    func start(_ payload: Payload) async throws {
        self.payload = payload
        latencies = payload.latencies
        followNetwork()
        try await connect()
        startWatching()
    }

    func stop() async {
        watch?.cancel()
        paths?.cancel()
        (watch, paths, current, since) = (nil, nil, nil, nil)
        // Whoever still waits for a measurement must not start it again.
        attempt += 1
        isRunning = false
        await backend.stop()
    }

    /// New settings or another choice while the VPN runs.
    func apply(_ new: Payload) async throws {
        guard let old = payload else { return }
        payload = new
        latencies.merge(new.latencies) { _, new in new }
        // Still starting: the start takes the new wish along. Two at once would let iOS say
        // "connected" with nothing behind it.
        guard isRunning || watch != nil else { return }
        let isSameChoice = old.choice == new.choice && old.identity == new.identity && old.servers == new.servers
        if isSameChoice, old.settings.mode.hasVPN == new.settings.mode.hasVPN {
            // Only DNS, routes or the loopback: the server stays.
            // While it is still choosing, the start takes them along.
            guard old.settings != new.settings, isRunning else { return }
            log.add("New settings")
            try await backend.update(new, server: current?.server)
            return
        }
        try await connect()
    }

    func measureNow() { nextMeasurement = .now }

    /// Answers from what is known. It never waits for WireGuard: if that hangs, the app has to
    /// hear about it.
    func status() -> Status {
        Status(
            phase: isOnline || payload?.settings.mode.hasVPN != true ? phase : .offline,
            mode: payload?.settings.mode ?? .vpnAndLoopback, server: current?.server.id, reason: current?.reason,
            latency: current.flatMap { latencies[$0.server.city] }, since: since, latencies: latencies, turned: turned, unanswered: unanswered)
    }

    // MARK: Connecting

    private func connect() async throws {
        guard let payload else { return }
        guard payload.settings.mode.hasVPN else {
            attempt += 1
            (queue, current) = ([], nil)
            try await run(payload, server: nil)
            (phase, since) = (.connected, .now)
            nextMeasurement = .distantFuture
            log.add("Loopback only")
            return
        }
        phase = .choosing
        since = nil
        attempt += 1
        let mine = attempt
        switch payload.choice {
        // Nothing to compare: connect at once and measure afterwards.
        case .city, .server: break
        case .smart, .country:
            if !selection.cities(for: payload.choice).allSatisfy({ latencies[$0] != nil }) { await measure() }
        }
        // The wish may have changed meanwhile.
        guard mine == attempt, let now = self.payload else { return }
        try await take(selection.queue(for: now.choice, latencies: latencies, seed: now.seed))
    }

    /// The first time this starts the adapter, afterwards it changes what runs.
    private func run(_ payload: Payload, server: Server?) async throws {
        guard !isRunning else { return try await backend.update(payload, server: server) }
        isRunning = true
        do { try await backend.start(payload, server: server) } catch {
            isRunning = false
            throw error
        }
    }

    private var selection: Selection { Selection(servers: payload?.servers ?? [], facts: payload?.facts ?? [:]) }

    private func take(_ candidates: [Selection.Candidate]) async throws {
        guard let payload, let first = candidates.first else { throw Backend.Problem.badConfiguration }
        attempt += 1
        queue = Array(candidates.dropFirst())
        current = first
        phase = .connecting
        health = HealthRule(at: .now)
        log.add("Trying \(first.server.id)")
        try await run(payload, server: first.server)
        // The wait for iOS doesn't count against the server.
        health = HealthRule(at: .now)
        nextMeasurement = .now + (latencies[first.server.city] == nil ? 3 : 600)
    }

    private func moveOn() async {
        guard let payload, let old = current else { return }
        unanswered += 1
        log.add("\(old.server.id) doesn't answer", isError: true)
        latencies[old.server.city] = nil
        since = nil
        let mine = attempt
        do {
            if !queue.isEmpty {
                let next = queue.map { Selection.Candidate(server: $0.server, reason: .instead(of: old.server.id)) }
                try await take(next)
            } else {
                // Everyone was tried. Look at the world again, and don't hurry.
                phase = .choosing
                try await Task.sleep(for: .seconds(5))
                latencies = [:]
                await measure()
                guard mine == attempt else { return }
                try await take(selection.queue(for: payload.choice, latencies: latencies, seed: payload.seed))
            }
        } catch is CancellationError {} catch {
            log.add("Could not change the server: \(error)", isError: true)
        }
    }

    // MARK: Watching

    private func startWatching() {
        watch?.cancel()
        watch = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                guard let pause = await self?.look(ticks) else { return }
                ticks += 1
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// One look at the tunnel. Answers how long to wait for the next one.
    private func look(_ tick: Int) async -> Duration {
        #if DEBUG
            if tick % 12 == 0 { log.add(String(format: "Memory: %.1f MB", Memory.used)) }
        #endif
        let before = current
        guard let statistics = await backend.statistics() else {
            missing += 1
            if isOnline, payload?.settings.mode.hasVPN == true, phase != .choosing, missing >= 6 {
                missing = 0
                log.add("WireGuard isn't running, starting it again", isError: true)
                await moveOn()
            }
            return .seconds(2)
        }
        missing = 0
        turned = statistics.turnedAround
        if tick == 5 { log.add(String(format: "Memory: %.1f MB", Memory.used)) }
        guard payload?.settings.mode.hasVPN == true, let current, current == before else { return .seconds(2) }
        let now = Date.now
        let bytes = statistics.received + statistics.sent
        if let traffic, bytes >= traffic.bytes, now > traffic.date {
            isBusy = Double(bytes - traffic.bytes) / now.timeIntervalSince(traffic.date) > 100_000
        }
        traffic = (now, bytes)

        // Another choice may have come in meanwhile, with a tunnel of its own to judge.
        guard self.current == current, phase != .choosing else { return .seconds(1) }
        switch health.check(
            received: statistics.received, sent: statistics.sent, handshake: statistics.handshake, isOnline: isOnline, at: now)
        {
        case .waiting: break
        case .healthy:
            if phase != .connected, isOnline, statistics.handshake > 0 {
                phase = .connected
                since = now
                unanswered = 0
                log.add("Connected to \(current.server.id)")
            }
        case .dead: await moveOn()
        }
        if phase == .connected, isOnline, now >= nextMeasurement { await compare() }
        return phase == .connected ? .seconds(5) : .seconds(1)
    }

    /// Measures again, and changes the city if that is clearly worth it.
    private func compare() async {
        await measure()
        guard let payload, let current, phase == .connected else { return }
        switch payload.choice {
        case .city, .server: return
        case .smart, .country: break
        }
        let city = switching.round(current: current.server.city, latencies: latencies, isBusy: isBusy, at: .now)
        nextMeasurement = .now + (switching.isWatching ? 40 : 600)
        guard let city else { return }
        log.add("\(Places.name(city)) is clearly quicker now")
        switching.switched(at: .now)
        do {
            try await take(selection.queue(for: payload.choice, latencies: latencies, seed: payload.seed))
        } catch { log.add("Could not change the city: \(error)", isError: true) }
    }

    // MARK: Measuring

    private func measure() async {
        guard let payload, !isMeasuring else { return }
        isMeasuring = true
        defer { isMeasuring = false }
        nextMeasurement = .now + 600
        let selection = selection
        var cities = selection.cities(for: payload.choice)
        // The own city always, or there would be nothing to compare with.
        if let own = current?.server.city, !cities.contains(own) { cities.append(own) }
        let targets = cities.compactMap { city -> Probe.Target? in
            let server = current?.server.city == city ? current?.server : selection.probe(for: city)
            return server.map { Probe.Target(city: city, host: $0.host) }
        }
        let result = await Probe.measure(targets, over: interface)
        // No answer from anyone says more about the network than about the cities.
        if result.isEmpty { return log.add("Nobody answered the measurement") }
        latencies = result
        log.add("Measured " + result.sorted { $0.value < $1.value }.map { "\($0.key) \(Selection.shown($0.value)) ms" }.joined(separator: ", "))
    }

    private func followNetwork() {
        paths?.cancel()
        paths = Task { [weak self] in
            for await path in NWPathMonitor() { await self?.changed(to: path) }
        }
    }

    private func changed(to path: NWPath) {
        isOnline = path.status != .unsatisfied
        interface = Probe.physicalInterface(of: path)
        let new = "\(interface?.name ?? "none") \(path.gateways)"
        guard new != network else { return }
        // Old numbers are from another place. Wait a moment until the new network is ready.
        if !network.isEmpty {
            log.add("The network changed")
            if isOnline { nextMeasurement = .now + 5 }
        }
        network = new
    }
}

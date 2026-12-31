import Foundation

/// Why a server was chosen. The app turns it into one line.
public enum Reason: Hashable, Sendable, Codable {
    /// Only with a number that was really measured. `of` counts cities that answered.
    case quickest(milliseconds: Int, of: Int)
    /// The city was the user's choice.
    case chosenCity
    case chosenServer
    /// Nothing answered the measurement, so the nearest by rough distance is tried.
    case nearest
    /// The server before it, named here, didn't answer.
    case instead(of: String)
}

/// Decides which cities to measure and which servers to try. Everything it needs is passed
/// in, so it can be tested with made-up numbers.
public struct Selection: Sendable {
    public struct Candidate: Hashable, Sendable {
        public var server: Server
        public var reason: Reason

        public init(server: Server, reason: Reason) {
            self.server = server
            self.reason = reason
        }
    }

    /// More would take longer than it helps.
    public static let mostCities = 8

    public var servers: [Server]
    public var facts: [String: ServerFacts]
    public var position: (latitude: Double, longitude: Double)

    public init(servers: [Server], facts: [String: ServerFacts] = [:], zone: TimeZone = .current) {
        self.servers = servers
        self.facts = facts
        self.position = Places.rough(zone)
    }

    // MARK: Which cities

    /// The cities worth measuring, nearest first.
    public func cities(for choice: Choice) -> [String] {
        let codes: Set<String>
        switch choice {
        case .smart: codes = Set(servers.map(\.city))
        case .country(let country): codes = Set(servers.lazy.filter { $0.country == country }.map(\.city))
        case .city(let city): codes = Set(servers.lazy.filter { $0.city == city }.map(\.city))
        case .server(let id): codes = Set(servers.lazy.filter { $0.id == id }.map(\.city))
        }
        let sorted = codes.map { ($0, distance($0)) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
        return Array(sorted.prefix(Self.mostCities))
    }

    private func distance(_ city: String) -> Double {
        // One that isn't in the table yet comes last, not never.
        guard let place = Places.place(city) else { return 30_000 }
        return Places.distance(position, (place.latitude, place.longitude))
    }

    // MARK: Which servers

    /// The servers of a city: the ones that are online first, then the fastest. Without the
    /// public list all are equal, and `seed` spreads people over them.
    public func servers(in city: String, seed: UInt64 = 0) -> [Server] {
        servers.filter { $0.city == city }
            .map { server -> (Server, Bool, Int, UInt64) in
                let fact = facts[server.id]
                return (server, fact?.isActive ?? true, fact?.gigabits ?? 0, Self.shuffle(server.id, seed))
            }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 }
                if a.2 != b.2 { return a.2 > b.2 }
                return a.3 == b.3 ? a.0.id < b.0.id : a.3 < b.3
            }
            .map(\.0)
    }

    /// Always the same for the same seed, unlike Swift's own hash.
    private static func shuffle(_ text: String, _ seed: UInt64) -> UInt64 {
        guard seed != 0 else { return 0 }
        return text.utf8.reduce(14_695_981_039_346_656_037 ^ seed) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    /// Who answers a measurement for a city.
    public func probe(for city: String) -> Server? { servers(in: city).first }

    /// The servers to try, best first. `latencies` holds milliseconds for the cities that answered.
    public func queue(for choice: Choice, latencies: [String: Double], seed: UInt64 = 0) -> [Candidate] {
        switch choice {
        case .server(let id):
            guard let chosen = servers.first(where: { $0.id == id }) else { return [] }
            // If it is down, its neighbours are the closest thing to what was asked for.
            let others = servers(in: chosen.city, seed: seed).filter { $0.id != id }
            return [Candidate(server: chosen, reason: .chosenServer)]
                + others.prefix(4).map { Candidate(server: $0, reason: .instead(of: id)) }
        case .city(let city):
            return servers(in: city, seed: seed).prefix(6).map { Candidate(server: $0, reason: .chosenCity) }
        case .smart, .country:
            let cities = cities(for: choice)
            let measured = cities.filter { latencies[$0] != nil }.sorted { latencies[$0]! < latencies[$1]! }
            guard let best = measured.first else {
                return cities.flatMap { servers(in: $0, seed: seed).prefix(2) }
                    .map { Candidate(server: $0, reason: .nearest) }
            }
            let reason = { (city: String) in
                Reason.quickest(milliseconds: Self.shown(latencies[city]!), of: measured.count)
            }
            let first = servers(in: best, seed: seed).prefix(3).map { Candidate(server: $0, reason: reason(best)) }
            let rest = measured.dropFirst().flatMap { city in
                servers(in: city, seed: seed).prefix(2).map { Candidate(server: $0, reason: .instead(of: first[0].server.id)) }
            }
            return first + rest
        }
    }

    /// Less than a millisecond is still one.
    public static func shown(_ milliseconds: Double) -> Int { max(1, Int(milliseconds.rounded())) }
}

/// Keeps the VPN from jumping between cities. A switch breaks open connections, so another
/// city has to be clearly better several times in a row.
public struct SwitchRule: Sendable, Equatable {
    /// It has to save at least this many milliseconds and this part of the time.
    public static let leastGain = 15.0
    public static let leastPart = 0.25
    public static let rounds = 3
    /// Seconds between two rounds that count. Someone who opens the list of servers three
    /// times doesn't want another city.
    public static let pause: TimeInterval = 30
    /// Seconds between two switches.
    public static let rest: TimeInterval = 600
    /// While a lot is loaded, only a gain like this is worth it.
    public static let gainWhileBusy = 60.0

    private var challenger: String?
    private var streak = 0
    private var last: Date?
    private var lastRound: Date?

    public init() {}

    /// True while a switch may be close, so the next round should come sooner.
    public var isWatching: Bool { streak > 0 }

    public mutating func switched(at now: Date) {
        (challenger, streak, last) = (nil, 0, now)
    }

    /// Takes one round of measurements and answers with the city to go to, or nothing.
    public mutating func round(
        current: String, latencies: [String: Double], isBusy: Bool = false, at now: Date
    ) -> String? {
        if let lastRound, now >= lastRound, now.timeIntervalSince(lastRound) < Self.pause { return nil }
        lastRound = now
        // Without a number for the own city there is nothing to compare. If the server is
        // down, `HealthRule` notices.
        guard let own = latencies[current],
            let best = latencies.filter({ $0.key != current }).min(by: { ($0.value, $0.key) < ($1.value, $1.key) }),
            own - best.value >= max(Self.leastGain, own * Self.leastPart),
            !isBusy || own - best.value >= Self.gainWhileBusy
        else {
            (challenger, streak) = (nil, 0)
            return nil
        }
        streak = challenger == best.key ? streak + 1 : 1
        challenger = best.key
        guard streak >= Self.rounds else { return nil }
        if let last, now.timeIntervalSince(last) < Self.rest { return nil }
        return best.key
    }
}

/// Notices a server that no longer answers.
///
/// A quiet tunnel is not a dead one: servers don't answer the small keepalive every 25
/// seconds. But they answer real data within 10 seconds, and WireGuard renews its keys every
/// two minutes. So what counts is data without an answer, or keys that got too old.
public struct HealthRule: Sendable, Equatable {
    /// How long a new server gets for its first handshake. WireGuard asks again after about 5
    /// seconds, and a change of the network can swallow one answer, so this gives it three tries.
    public static let patience: TimeInterval = 12
    /// How long real data may stay without an answer. WireGuard asks for a new handshake
    /// after 15 seconds, so this gives it two tries.
    public static let silence: TimeInterval = 25
    /// More than the keepalives of that time, less than one handshake and a packet.
    public static let realData: Int64 = 200
    /// Keys are renewed after 120 seconds, at the next keepalive.
    public static let oldestKeys: TimeInterval = 190

    public enum Verdict: Equatable, Sendable { case waiting, healthy, dead }

    private var since: Date
    private var hasAnswered = false
    private var received: Int64 = 0
    /// What had been sent when the server was last heard.
    private var sentBefore: Int64 = 0
    /// Since when real data has been without an answer.
    private var asked: Date?
    private var lastCheck: Date?
    /// A longer time without a check means that the phone was asleep.
    static let longestPause: TimeInterval = 20

    public init(at now: Date) { since = now }

    /// `handshake` is in seconds since 1970, 0 for none.
    public mutating func check(received: Int64, sent: Int64, handshake: Int64, isOnline: Bool, at now: Date) -> Verdict {
        defer { lastCheck = now }
        if let lastCheck, abs(now.timeIntervalSince(lastCheck)) > Self.longestPause {
            // Nothing was sent or heard meanwhile, and the keys got old. That's no one's fault.
            since = now
            (asked, self.received, sentBefore) = (nil, received, sent)
        }
        guard isOnline else {
            // Without a network nobody can answer. Start counting when it is back.
            since = now
            (asked, self.received, sentBefore) = (nil, received, sent)
            return hasAnswered ? .healthy : .waiting
        }
        if !hasAnswered {
            guard handshake > 0 else { return now.timeIntervalSince(since) >= Self.patience ? .dead : .waiting }
            hasAnswered = true
            since = now
        }
        // Less than before: the backend was started again and counts from zero.
        if received != self.received || sent < sentBefore {
            (asked, self.received, sentBefore) = (nil, received, sent)
        } else if sent - sentBefore > Self.realData, asked == nil {
            asked = now
        }
        if let asked, now.timeIntervalSince(asked) >= Self.silence { return .dead }
        // After being offline, the time counts from when the network came back.
        let renewed = max(since, Date(timeIntervalSince1970: TimeInterval(handshake)))
        return now.timeIntervalSince(renewed) >= Self.oldestKeys ? .dead : .healthy
    }
}

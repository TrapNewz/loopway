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
    /// Nothing answered, and nobody knows where it is either. It is only tried.
    case untested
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
    /// Of servers whose place nobody knows. Only measuring says which one is near, so it's more.
    public static let mostUnknown = 24

    public var servers: [Server]
    public var facts: [String: ServerFacts]
    public var position: (latitude: Double, longitude: Double)
    /// True if iOS said where the phone is, false if only the time zone did.
    public let isLocated: Bool

    public init(servers: [Server], facts: [String: ServerFacts] = [:], zone: TimeZone = .current, position: Position? = nil, at now: Date = .now) {
        self.servers = servers
        self.facts = facts
        // Where the phone really is, if that is known and not from before a journey.
        if let position, position.isUsable(at: now, zone: zone.identifier) {
            self.position = (position.latitude, position.longitude)
            isLocated = true
        } else {
            self.position = Places.rough(zone)
            isLocated = false
        }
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
        // The ones that are or could be the nearest. A country without a city could be just over
        // the border, so it's measured, but it doesn't come first for that.
        let placed = codes.compactMap { city in
            Places.distances(from: position, to: city).map { (city: city, likely: $0.likely, least: $0.least) }
        }
        let near = placed.sorted { ($0.least, $0.city) < ($1.least, $1.city) }.prefix(Self.mostCities)
            .sorted { ($0.likely, $0.city) < ($1.likely, $1.city) }.map(\.city)
        return near + spread(codes.filter { code in !placed.contains { $0.city == code } })
    }

    /// Places nobody knows, after all others and besides them. If there are too many, from as many
    /// networks as possible: servers with addresses close to each other often stand together.
    private func spread(_ codes: Set<String>) -> [String] {
        guard !codes.isEmpty else { return [] }
        var hosts: [String: String] = [:]
        for server in servers where codes.contains(server.city) { hosts[server.city] = server.host }
        var networks: [String: Int] = [:]
        let turns = codes.sorted().map { city -> (turn: Int, city: String) in
            let network = Self.network(of: hosts[city] ?? "")
            defer { networks[network, default: 0] += 1 }
            return (networks[network, default: 0], city)
        }
        return turns.sorted { $0 < $1 }.prefix(Self.mostUnknown).map(\.city)
    }

    /// The first half of an IPv4 address, the first two groups of an IPv6 one, or the whole name.
    private static func network(of host: String) -> String {
        guard let range = IPRange(host) else { return host }
        return host.split(separator: range.isIPv6 ? ":" : ".").prefix(2).joined(separator: ".")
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
    public func probe(for city: String) -> Server? { servers(in: city).first { !$0.isHere } }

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
            let latencies = latencies.filter { $0.value.isTime }
            let measured = cities.filter { latencies[$0] != nil }.sorted { (latencies[$0]!, $0) < (latencies[$1]!, $1) }
            guard let best = measured.first else {
                return cities.flatMap { city in
                    servers(in: city, seed: seed).prefix(2).map { Candidate(server: $0, reason: Places.isKnown(city) ? .nearest : .untested) }
                }
            }
            let reason = { (city: String) in
                Reason.quickest(milliseconds: Self.shown(latencies[city]!), of: measured.count)
            }
            let first = servers(in: best, seed: seed).prefix(3).map { Candidate(server: $0, reason: reason(best)) }
            let rest = measured.dropFirst().flatMap { city in
                servers(in: city, seed: seed).prefix(2).map { Candidate(server: $0, reason: .instead(of: first[0].server.id)) }
            }
            // Some never answer a ping and work all the same. When all others were tried, they are
            // what is left. One of each, or it would take too long to come back to the first.
            let silent = cities.filter { latencies[$0] == nil }.compactMap { city in
                servers(in: city, seed: seed).first.map { Candidate(server: $0, reason: .instead(of: first[0].server.id)) }
            }
            return first + rest + silent
        }
    }

    /// Less than a millisecond is still one.
    public static func shown(_ milliseconds: Double) -> Int { milliseconds.isTime ? max(1, Int(min(milliseconds, 99_999).rounded())) : 1 }

    /// Why this one, for the live log. Never where the phone is.
    public func note(for candidate: Candidate) -> String {
        let source = isLocated ? "place from the location" : "place from the time zone"
        let why = switch candidate.reason {
        case .quickest(let milliseconds, let count): "quickest of \(count), \(milliseconds) ms, \(source)"
        case .chosenCity: "you picked this city"
        case .chosenServer: "you picked this server"
        case .nearest: "nearest, nothing measured, \(source)"
        case .untested: "nothing measured, and its place isn't known"
        case .instead(let id): "\(id) didn't answer"
        }
        return "Trying \(candidate.server.id): \(why)"
    }
}

extension Double {
    /// Whether it can be a time that was measured. Anything else would win or lose every comparison.
    var isTime: Bool { isFinite && self >= 0 }
}

/// When the user asks for the best server right now. One fresh look is enough then, but a
/// change that nobody would feel still isn't worth breaking open connections.
public enum RefreshRule {
    public static let leastGain = 5.0

    /// The city to go to, or nothing if the one in use is as good. Without a number for both
    /// there is nothing to compare.
    public static func city(current: String, latencies: [String: Double]) -> String? {
        guard let own = latencies[current], own.isTime,
            let best = latencies.filter({ $0.value.isTime }).min(by: { ($0.value, $0.key) < ($1.value, $1.key) }), own - best.value >= leastGain
        else { return nil }
        return best.key
    }
}

/// Every visit of the list of servers asks for new numbers. That often they don't change.
public enum MeasureRule {
    public static let pause: TimeInterval = 30

    public static func next(after last: Date?, at now: Date) -> Date {
        guard let last, last <= now else { return now }
        return max(now, last.addingTimeInterval(pause))
    }
}

/// Keeps the VPN from jumping between cities. A switch breaks open connections, so another
/// city has to be clearly better several times in a row.
///
/// Right after connecting little is open that could break, and staying in the wrong city for
/// an hour is worse than one early change. So there less is enough, once.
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

    /// Seconds after connecting in which less is enough. It ends with the first switch.
    public static let early: TimeInterval = 180
    /// What it has to save then. More than two cities that are the same differ by chance.
    public static let earlyGain = 8.0
    public static let earlyPart = 0.15
    public static let earlyRounds = 2
    public static let earlyPause: TimeInterval = 10

    /// Seconds in which a city whose server didn't connect isn't gone back to. A server can answer
    /// pings for years after the subscription ended. Each time it fails again, it is twice as long.
    public static let distrust: TimeInterval = 3600
    public static let longestDistrust: TimeInterval = 8 * 3600
    /// If it didn't answer pings either, a number for it means that something has changed.
    public static let silentDistrust: TimeInterval = 600

    private struct Failure: Equatable, Sendable {
        var last: Date
        var count: Int
        var isSilent: Bool
    }
    private var failures: [String: Failure] = [:]
    private var challenger: String?
    private var streak = 0
    private var last: Date?
    private var lastRound: Date?
    /// When the user connected, or chose something else. Nothing once it switched by itself.
    private var began: Date?

    public init() {}

    /// True while a switch may be close, so the next round should come sooner.
    public var isWatching: Bool { streak > 0 }

    /// Seconds until the next round is worth it.
    public func wait(at now: Date) -> TimeInterval {
        guard isWatching else { return 600 }
        return isEarly(at: now) ? Self.earlyPause : 40
    }

    /// The user connected or chose. Everything before that doesn't count anymore.
    public mutating func connected(at now: Date) {
        self = SwitchRule()
        began = now
    }

    public mutating func switched(at now: Date) {
        (challenger, streak, last, began) = (nil, 0, now, nil)
    }

    /// The server of this city didn't answer, and another city is next. `isSilent`: nobody there
    /// answered a ping either.
    public mutating func failed(_ city: String, isSilent: Bool = false, at now: Date) {
        switched(at: now)
        failures[city] = Failure(last: now, count: (failures[city]?.count ?? 0) + 1, isSilent: isSilent)
    }

    /// Whether a good number for this city says that it would connect.
    public func trusts(_ city: String, at now: Date) -> Bool {
        guard let failure = failures[city] else { return true }
        let pause = min(Self.longestDistrust, (failure.isSilent ? Self.silentDistrust : Self.distrust) * pow(2, Double(failure.count - 1)))
        // `abs`, because a clock can be put back.
        return abs(now.timeIntervalSince(failure.last)) >= pause
    }

    /// Whether the user connected or chose just now, and nothing has switched since.
    public func isEarly(at now: Date) -> Bool {
        guard let began else { return false }
        return now >= began && now.timeIntervalSince(began) < Self.early
    }

    /// Takes one round of measurements and answers with the city to go to, or nothing.
    public mutating func round(
        current: String, latencies: [String: Double], isBusy: Bool = false, at now: Date
    ) -> String? {
        let isEarly = isEarly(at: now)
        let (gain, part) = isEarly ? (Self.earlyGain, Self.earlyPart) : (Self.leastGain, Self.leastPart)
        if let lastRound, now >= lastRound, now.timeIntervalSince(lastRound) < (isEarly ? Self.earlyPause : Self.pause) { return nil }
        lastRound = now
        // Without a number for the own city there is nothing to compare. If the server is
        // down, `HealthRule` notices.
        guard let own = latencies[current], own.isTime,
            let best = latencies.filter({ $0.key != current && $0.value.isTime && trusts($0.key, at: now) }).min(by: { ($0.value, $0.key) < ($1.value, $1.key) }),
            own - best.value >= max(gain, own * part),
            !isBusy || own - best.value >= Self.gainWhileBusy
        else {
            (challenger, streak) = (nil, 0)
            return nil
        }
        streak = challenger == best.key ? streak + 1 : 1
        challenger = best.key
        guard streak >= (isEarly ? Self.earlyRounds : Self.rounds) else { return nil }
        if let last, now >= last, now.timeIntervalSince(last) < Self.rest { return nil }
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
    /// The last handshake, and how many in a row came early with nothing else after the one before.
    private var shaken: Int64 = 0
    private var early = 0
    /// What an answer to a handshake counts, and a handshake that the server began.
    private static let handshakeSizes: Set<Int64> = [92, 148]
    /// Without a need for it, WireGuard makes new keys after 120 seconds. Sooner only if data had no
    /// answer for 15 seconds.
    private static let earliestKeys: Int64 = 100
    /// So many of those mean that handshakes get through and data doesn't.
    private static let mostEarly = 2
    /// A longer time without a check means that the phone was asleep.
    static let longestPause: TimeInterval = 20

    /// For a server that speaks OpenVPN: `handshake` is the time of now while it is connected, and 0
    /// while it isn't. Whether the server is still there is watched elsewhere.
    private let isSteady: Bool
    /// It connects in several steps, and may try another port in between.
    public static let steadyPatience: TimeInterval = 30

    public init(at now: Date, isSteady: Bool = false) { (since, self.isSteady) = (now, isSteady) }

    /// `handshake` is in seconds since 1970, 0 for none.
    public mutating func check(received: Int64, sent: Int64, handshake: Int64, isOnline: Bool, at now: Date) -> Verdict {
        defer { lastCheck = now }
        if let lastCheck, abs(now.timeIntervalSince(lastCheck)) > Self.longestPause {
            // Nothing was sent or heard meanwhile, and the keys got old. That's no one's fault.
            (since, early) = (now, 0)
            (asked, self.received, sentBefore) = (nil, received, sent)
        }
        guard isOnline else {
            // Without a network nobody can answer. Start counting when it is back.
            (since, early) = (now, 0)
            (asked, self.received, sentBefore) = (nil, received, sent)
            return hasAnswered ? .healthy : .waiting
        }
        if isSteady {
            if handshake == 0 {
                (asked, self.received, sentBefore) = (nil, received, sent)
                return now.timeIntervalSince(since) >= Self.steadyPatience ? .dead : hasAnswered ? .healthy : .waiting
            }
            (hasAnswered, since) = (true, now)
        } else if !hasAnswered {
            guard handshake > 0 else { return now.timeIntervalSince(since) >= Self.patience ? .dead : .waiting }
            hasAnswered = true
            since = now
        }
        // Less than before: the backend was started again and counts from zero.
        if received != self.received || sent < sentBefore {
            let isOnlyHandshake = handshake > shaken && shaken > 0 && Self.handshakeSizes.contains(received - self.received)
            early = isOnlyHandshake && handshake - shaken < Self.earliestKeys ? early + 1 : 0
            (asked, self.received, sentBefore) = (nil, received, sent)
        } else if sent - sentBefore > Self.realData, asked == nil {
            asked = now
        }
        shaken = max(shaken, handshake)
        if early >= Self.mostEarly { return .dead }
        if let asked, now.timeIntervalSince(asked) >= Self.silence { return .dead }
        // After being offline, the time counts from when the network came back.
        let renewed = max(since, Date(timeIntervalSince1970: TimeInterval(handshake)))
        return now.timeIntervalSince(renewed) >= Self.oldestKeys ? .dead : .healthy
    }
}

import Foundation

/// Everything the tunnel needs, handed over when it starts. The tunnel keeps its own copy in
/// its own Keychain: an App Group or a shared Keychain may not survive signing.
public struct Payload: Hashable, Codable, Sendable {
    /// The first one, and before 0.3.0 the only one.
    public var identity: Identity?
    /// All of them. `Server.identity` points in here. Nothing in copies saved before 0.3.0.
    public var identities: [Identity]?
    public var servers: [Server]
    public var facts: [String: ServerFacts]
    public var settings: TunnelSettings
    public var choice: Choice
    /// Milliseconds the app measured just before, by city.
    public var latencies: [String: Double]
    /// Spreads people over servers that are equally good.
    public var seed: UInt64
    /// Where the extension listens for the app. Without it only iOS's own way is left.
    public var line: Line?
    /// Where the phone is, if the user allowed it. The extension can't ask iOS itself.
    public var position: Position?
    /// The language for telling about a new server, `en` or `fr`. Nothing if nobody wants to hear of it.
    public var news: String?

    public init(
        identities: [Identity], servers: [Server], facts: [String: ServerFacts] = [:], settings: TunnelSettings,
        choice: Choice, latencies: [String: Double] = [:], seed: UInt64 = 0, line: Line? = nil,
        position: Position? = nil, news: String? = nil
    ) {
        (self.identity, self.identities) = (identities.first, identities)
        (self.servers, self.facts, self.settings) = (servers, facts, settings)
        (self.choice, self.latencies, self.seed, self.line, self.position, self.news) = (choice, latencies, seed, line, position, news)
    }

    /// What to be for this server. Without one, the first.
    public func identity(for server: Server?) -> Identity? {
        guard let place = server?.identity, let identities else { return identity }
        return identities.indices.contains(place) ? identities[place] : nil
    }

    /// The servers that can stand in for each other. A way into one network at home is no
    /// replacement for the VPN: whoever is sent there would be without it and not know. And the
    /// other way around, nobody finds their home behind another server.
    ///
    /// One that wants a login nobody has typed yet can't stand in for anyone.
    public var usable: [Server] {
        let isReady = { (server: Server) in identity(for: server).map { $0.openVPN?.needsLogin != true } == true }
        let ways = (identities ?? [identity].compactMap(\.self)).map(\.takesInternet)
        guard ways.contains(false) else { return servers.filter(isReady) }
        let takesInternet = { (server: Server) -> Bool? in
            let place = server.identity ?? 0
            return ways.indices.contains(place) ? ways[place] : nil
        }
        let isWanted: Bool
        switch choice {
        case .smart: isWanted = servers.contains { takesInternet($0) == true }
        case .country(let country): isWanted = servers.contains { $0.country == country && takesInternet($0) == true }
        case .city(let city): isWanted = servers.contains { $0.city == city && takesInternet($0) == true }
        case .server(let id):
            let chosen = servers.first { $0.id == id }
            isWanted = chosen.flatMap(takesInternet) ?? true
            // The office is no replacement for home either, also if both are in the same city.
            if let chosen, !isWanted { return servers.filter { ($0.identity ?? 0) == (chosen.identity ?? 0) && isReady($0) } }
        }
        return servers.filter { takesInternet($0) == isWanted && isReady($0) }
    }

    /// Whether what was chosen is a way into the internet, and not only into some networks.
    public var takesInternet: Bool { usable.first.flatMap(identity(for:))?.takesInternet != false }

    /// Whether iOS should let nothing out around the VPN. Not if the server is only a way into
    /// some networks: everything else would be cut off, also with the VPN on. iOS only looks at
    /// this when it starts the VPN, so whoever changes it has to start again.
    public var cutsOff: Bool { settings.mode.hasVPN && settings.blocksWithoutVPN && takesInternet }

    /// Names of the start options.
    public static let optionKey = "loopway"
    /// Starts the extension only to let it delete its copy.
    public static let forgetKey = "loopway-forget"
}

/// A way from the app to the extension that doesn't depend on how both were signed: a port on
/// 127.0.0.1, which never leaves the phone, and a secret that only the two of them know.
public struct Line: Hashable, Codable, Sendable {
    /// If the first one is taken, the next ones are tried.
    public static let tries: UInt16 = 5

    public var port: UInt16
    public var secret: SecretKey

    public init?(port: UInt16, secret: Data) {
        guard port > 1024, port <= UInt16.max - Self.tries, let secret = SecretKey(base64: secret.base64EncodedString()) else { return nil }
        (self.port, self.secret) = (port, secret)
    }

    public var ports: [UInt16] { (0..<Self.tries).map { port + $0 } }
}

/// From the app to the running tunnel.
public enum Request: Codable, Sendable, Equatable {
    case status
    /// Log lines after this number.
    case log(after: Int)
    case apply(Payload)
    case measure
    /// The same as `apply`, and then looks for the best server again from the new place.
    case refresh(Payload)
    /// Deletes the tunnel's copy of everything.
    case forget
}

public struct Status: Codable, Sendable, Equatable {
    public enum Phase: String, Codable, Sendable { case choosing, connecting, connected, offline }

    public var phase: Phase
    public var mode: Mode
    public var server: String?
    public var reason: Reason?
    /// Milliseconds to the city of the server, if it was measured.
    public var latency: Double?
    public var since: Date?
    public var latencies: [String: Double]
    /// Packets the loopback turned around.
    public var turned: Int64
    /// How many servers in a row gave no answer.
    public var unanswered: Int
    /// Nobody took the user name and the password. There is no use in trying again before someone
    /// types others.
    public var isRefused: Bool?

    public init(
        phase: Phase, mode: Mode, server: String? = nil, reason: Reason? = nil, latency: Double? = nil,
        since: Date? = nil, latencies: [String: Double] = [:], turned: Int64 = 0, unanswered: Int = 0, isRefused: Bool? = nil
    ) {
        (self.phase, self.mode, self.server, self.reason) = (phase, mode, server, reason)
        (self.latency, self.since, self.latencies, self.turned) = (latency, since, latencies, turned)
        (self.unanswered, self.isRefused) = (unanswered, isRefused)
    }
}

public struct LogLine: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var date: Date
    public var text: String
    public var isError: Bool

    public init(id: Int, date: Date, text: String, isError: Bool) {
        (self.id, self.date, self.text, self.isError) = (id, date, text, isError)
    }
}

public enum Answer: Codable, Sendable, Equatable {
    case status(Status)
    case log([LogLine])
    case done
    case failed
}

/// The last lines of the log, without anything secret.
public struct LogBook: Sendable {
    private var lines: [LogLine] = []
    private var next = 1
    private let most: Int

    private struct Repeated {
        var count = 1
        var first: Date
        var last: Date
        var isError: Bool
    }

    /// What WireGuard said a moment ago, and how often.
    private var repeated: [String: Repeated] = [:]
    /// Longer than the 5 seconds between two calls of a server that got no answer.
    private static let pause: TimeInterval = 12
    private static let longest: TimeInterval = 600

    public init(most: Int = 400) { self.most = most }

    /// The same line of WireGuard again and again is written once, and once more with a count
    /// when it stops, or after ten minutes.
    public mutating func add(_ text: String, isError: Bool = false, at date: Date = Date()) {
        let text = Self.clean(text)
        let isTalk = text.hasPrefix(Self.wireGuard)
        // Around what Loopway does itself, the order of everything matters: begin again.
        count { !isTalk || abs(date.timeIntervalSince($0.last)) > Self.pause || date.timeIntervalSince($0.first) > Self.longest }
        if isTalk {
            guard repeated[text] == nil else {
                repeated[text]?.count += 1
                repeated[text]?.last = date
                return
            }
            repeated[text] = Repeated(first: date, last: date, isError: isError)
        }
        append(text, isError, date)
    }

    private mutating func count(_ isOver: (Repeated) -> Bool) {
        for (text, seen) in repeated.filter({ isOver($0.value) }).sorted(by: { $0.value.last < $1.value.last }) {
            repeated[text] = nil
            if seen.count > 1 { append("\(text) (\(seen.count) times)", seen.isError, seen.last) }
        }
    }

    private mutating func append(_ text: String, _ isError: Bool, _ date: Date) {
        lines.append(LogLine(id: next, date: date, text: text, isError: isError))
        next += 1
        Self.shorten(&lines, to: most)
    }

    /// In front of what WireGuard says itself.
    public static let wireGuard = "WireGuard: "
    public static let openVPN = "OpenVPN: "

    /// WireGuard talks a lot, so its oldest lines go first.
    public static func shorten(_ lines: inout [LogLine], to most: Int) {
        while lines.count > most { lines.remove(at: lines.firstIndex { $0.text.hasPrefix(wireGuard) && !$0.isError } ?? 0) }
    }

    /// Everything, if the number is from a log before this one.
    public func after(_ id: Int) -> [LogLine] { id >= next ? lines : lines.filter { $0.id > id } }

    public mutating func clear() { (lines, repeated) = ([], [:]) }

    /// Blacks out keys, account numbers, the phone's own address in the tunnel, the address of the
    /// server (it may stand at the user's home), the ID of a NextDNS profile, and places. WireGuard
    /// shortens keys by itself; this is for whatever slips through.
    public static func clean(_ text: String) -> String {
        let clean = text
            .replacing(#/[A-Za-z0-9+\/]{42,}={0,2}/#, with: "[hidden]")
            // API keys
            .replacing(#/[A-Fa-f0-9]{24,}/#, with: "[hidden]")
            .replacing(#/\b[0-9]{4}[ -]?[0-9]{4}[ -]?[0-9]{4}[ -]?[0-9]{4}\b/#, with: "[hidden]")
            // Those inside networks. The loopback's own are the same on every phone.
            .replacing(#/\b(?!10\.7\.0\.(?:[01]|53)\b)(?:10|100\.(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])|172\.(?:1[6-9]|2[0-9]|3[01])|192\.168)(?:\.[0-9]{1,3}){2,3}\b/#) {
                $0.0.split(separator: ".").count == 4 ? "[address]" : String($0.0)
            }
            .replacing(#/\b[Ff][CcDd][0-9A-Fa-f]{2}:[0-9A-Fa-f:]+/#, with: "[address]")
            // With a port it's a server. Behind 127.0.0.1 the app and its VPN part talk.
            .replacing(#/(?:\b(?!127\.0\.0\.1:)(?!0\.0\.0\.0:)[0-9]{1,3}(?:\.[0-9]{1,3}){3}|\[[0-9A-Fa-f]{1,4}:[0-9A-Fa-f:.]+\]):([0-9]{1,5})\b/#) { "[server]:\($0.1)" }
            .replacing(#/nextdns\.io\/[^\s"'<>)]+/#.ignoresCase(), with: "nextdns.io/[profile]")
            .replacing(#/[A-Za-z0-9\-]+\.dns\.nextdns\.io/#.ignoresCase(), with: "[profile].dns.nextdns.io")
            // The ID stands at the end of these addresses.
            .replacing(#/2a07:a8c[01]:[0-9a-f:]+/#.ignoresCase(), with: "[profile]")
            .replacing(#/(profile\\?"?\s*[:=]\s*\\?"?)[a-z0-9]{4,32}/#.ignoresCase()) { "\($0.1)[profile]" }
            .replacing(#/((?:latitude|longitude)\\?"?\s*[:=]\s*)-?[0-9.]+/#.ignoresCase()) { "\($0.1)[place]" }
        // Last, or a key that was cut in two would not look like one anymore.
        return String(clean.prefix(1000))
    }
}

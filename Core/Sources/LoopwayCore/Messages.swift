import Foundation

/// Everything the tunnel needs, handed over when it starts. The tunnel keeps its own copy in
/// its own Keychain: an App Group or a shared Keychain may not survive signing.
public struct Payload: Hashable, Codable, Sendable {
    public var identity: Identity?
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

    public init(
        identity: Identity?, servers: [Server], facts: [String: ServerFacts] = [:], settings: TunnelSettings,
        choice: Choice, latencies: [String: Double] = [:], seed: UInt64 = 0, line: Line? = nil
    ) {
        (self.identity, self.servers, self.facts, self.settings) = (identity, servers, facts, settings)
        (self.choice, self.latencies, self.seed, self.line) = (choice, latencies, seed, line)
    }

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

    public init(
        phase: Phase, mode: Mode, server: String? = nil, reason: Reason? = nil, latency: Double? = nil,
        since: Date? = nil, latencies: [String: Double] = [:], turned: Int64 = 0, unanswered: Int = 0
    ) {
        (self.phase, self.mode, self.server, self.reason) = (phase, mode, server, reason)
        (self.latency, self.since, self.latencies, self.turned) = (latency, since, latencies, turned)
        self.unanswered = unanswered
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

    public init(most: Int = 400) { self.most = most }

    public mutating func add(_ text: String, isError: Bool = false, at date: Date = Date()) {
        lines.append(LogLine(id: next, date: date, text: Self.clean(text), isError: isError))
        next += 1
        Self.shorten(&lines, to: most)
    }

    /// In front of what WireGuard says itself.
    public static let wireGuard = "WireGuard: "

    /// WireGuard talks a lot, so its oldest lines go first.
    public static func shorten(_ lines: inout [LogLine], to most: Int) {
        while lines.count > most { lines.remove(at: lines.firstIndex { $0.text.hasPrefix(wireGuard) && !$0.isError } ?? 0) }
    }

    /// Everything, if the number is from a log before this one.
    public func after(_ id: Int) -> [LogLine] { id >= next ? lines : lines.filter { $0.id > id } }

    public mutating func clear() { lines = [] }

    /// Blacks out keys, account numbers and the phone's own address in the tunnel. WireGuard
    /// shortens keys by itself; this is for whatever slips through.
    public static func clean(_ text: String) -> String {
        String(text.prefix(1000))
            .replacing(#/[A-Za-z0-9+\/]{42,}={0,2}/#, with: "[hidden]")
            .replacing(#/\b[0-9]{4}[ -]?[0-9]{4}[ -]?[0-9]{4}[ -]?[0-9]{4}\b/#, with: "[hidden]")
            .replacing(#/\b10\.(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}\b/#, with: "[address]")
    }
}

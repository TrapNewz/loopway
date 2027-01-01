import Foundation

/// What the VPN part tells when it has changed the server by itself.
public struct ServerNews: Equatable, Sendable {
    public struct Stop: Equatable, Sendable {
        public var server: Server
        public var milliseconds: Double?

        public init(_ server: Server, _ milliseconds: Double?) { (self.server, self.milliseconds) = (server, milliseconds) }
    }

    public enum Cause: Equatable, Sendable { case faster, silent }

    public var old: Stop
    public var new: Stop
    /// Nothing if none of them is the whole truth.
    public var cause: Cause?
    /// Soon after the last one: it takes that one's place, and the screen stays dark.
    public var isQuiet: Bool

    public init(old: Stop, new: Stop, cause: Cause?, isQuiet: Bool = false) { (self.old, self.new, self.cause, self.isQuiet) = (old, new, cause, isQuiet) }
}

/// Decides when there is something to tell. Only once the new server is connected: on the way
/// there several may fail, and none of them is where the phone ended up.
public struct NewsRule: Sendable {
    /// Seconds after one that lit up the screen in which the next ones don't.
    public static let calm: TimeInterval = 600

    private var left: (stop: ServerNews.Stop, cause: ServerNews.Cause?, goal: String?)?
    private var loud: Date?

    public init() {}

    /// The VPN part goes away from a server that was connected. `goal`: the city that was faster.
    public mutating func leaves(_ stop: ServerNews.Stop, _ cause: ServerNews.Cause?, to goal: String? = nil) { left = left ?? (stop, cause, goal) }

    /// The user chose or connected. Whoever did that looks at the app and knows.
    public mutating func forget() { left = nil }

    /// Connected. `isTold`: someone wants to hear about it.
    public mutating func arrives(at stop: ServerNews.Stop, isTold: Bool, now: Date) -> ServerNews? {
        defer { left = nil }
        // Back where it was, for example after a tunnel without reception.
        guard let left, left.stop.server.id != stop.server.id, isTold else { return nil }
        var cause = left.cause
        // The quick one didn't connect, and this is the next best. Or it isn't quicker anymore, by
        // the numbers one can read.
        if cause == .faster {
            let times = (left.stop.milliseconds.map(Selection.shown), stop.milliseconds.map(Selection.shown))
            if left.goal != stop.server.city || !((times.1 ?? .max) < (times.0 ?? 0)) { cause = nil }
        }
        // `abs`, because a clock can be put back.
        let isQuiet = loud.map { abs(now.timeIntervalSince($0)) < Self.calm } ?? false
        if !isQuiet { loud = now }
        return ServerNews(old: left.stop, new: stop, cause: cause, isQuiet: isQuiet)
    }
}

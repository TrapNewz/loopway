import COpenVPN
import Foundation
import LoopwayCore
import Synchronization

/// One connection to an OpenVPN server at a time. Packets come and go through a pair of sockets:
/// one end is for the tunnel, the other one for the connection.
///
/// Everything happens on a queue of its own. Stopping waits for the connection's thread, and that
/// may be waiting for iOS.
final class Carrier: @unchecked Sendable {
    enum Problem: Error, CustomStringConvertible {
        case noSockets
        case refused(String)

        var description: String {
            switch self {
            case .noSockets: "no sockets for the packets"
            case .refused(let why): "the file can't be used: \(why)"
            }
        }
    }

    /// Why it ended by itself.
    enum Ending: Equatable, Sendable {
        /// The server didn't take the user name or the password. Once more would be refused again,
        /// and some servers lock an account after a few times.
        case login
        /// It ends connections that nobody uses for a while. That's no failure.
        case idle
        case other
    }

    struct Numbers: Sendable {
        var received: Int64
        var sent: Int64
        var isConnected: Bool
    }

    /// The end for the tunnel. It stays open, so that the next tunnel can have it too.
    let inside: Int32
    private let outside: Int32
    private let log: Log
    private let queue = DispatchQueue(label: "Carrier")
    private var client: OpaquePointer?
    private var talk: Talk?
    private var isPaused = false

    /// What the connection's thread says. It lives as long as the connection.
    fileprivate final class Talk: Sendable {
        let log: Log
        let socket: Int32
        /// The server's wishes for the tunnel. Answers whether iOS took them.
        let settle: @Sendable (String) -> Bool
        let ending = Mutex<Ending?>(nil)

        init(log: Log, socket: Int32, settle: @escaping @Sendable (String) -> Bool) { (self.log, self.socket, self.settle) = (log, socket, settle) }
    }

    init(log: Log) throws {
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0 else { throw Problem.noSockets }
        (inside, outside) = (pair[0], pair[1])
        self.log = log
        // Enough for a moment of full speed. Whatever doesn't fit is lost, and sent again.
        var size: Int32 = 512 << 10
        for socket in pair {
            for way in [SO_SNDBUF, SO_RCVBUF] { setsockopt(socket, SOL_SOCKET, way, &size, socklen_t(MemoryLayout<Int32>.size)) }
        }
    }

    deinit {
        end()
        close(inside)
        close(outside)
    }

    // MARK: What can be asked for

    /// The connection before, if there is one, ends first.
    func start(_ file: String, _ login: OpenVPN.Login?, settle: @escaping @Sendable (String) -> Bool) async throws {
        try await run { [self] in
            end()
            let talk = Talk(log: log, socket: outside, settle: settle)
            let callbacks = ovpn_callbacks(
                context: Unmanaged.passUnretained(talk).toOpaque(),
                open: { context, settings in
                    guard let talk = Talk.of(context), let settings, talk.settle(String(cString: settings)) else { return -1 }
                    return dup(talk.socket)
                },
                event: { context, name, info, isFatal in
                    guard let talk = Talk.of(context), let name else { return }
                    talk.heard(String(cString: name), info.map { String(cString: $0) } ?? "", isFatal: isFatal != 0)
                },
                log: { context, text in
                    guard let talk = Talk.of(context), let text else { return }
                    talk.wrote(String(cString: text))
                })
            var problem = [CChar](repeating: 0, count: 500)
            let size = Int32(problem.count)
            let made = (login?.user ?? "").withCString { user in
                (login?.password ?? "").withCString { password in
                    (login?.keyPassword ?? "").withCString { keyPassword in
                        "Loopway".withCString { app in
                            let secrets = ovpn_secrets(user: user, password: password, key_password: keyPassword, app: app)
                            return withUnsafePointer(to: secrets) { secrets in withUnsafePointer(to: callbacks) { ovpn_start(file, secrets, $0, &problem, size) } }
                        }
                    }
                }
            }
            guard let made else {
                let why = problem.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                throw Problem.refused(why)
            }
            (client, self.talk) = (made, talk)
            if isPaused { ovpn_pause(made) }
        }
    }

    func stop() async { try? await run { self.end() } }

    /// Without a network nobody tries. Another one needs a new connection: the server knows the
    /// phone by the address it came from.
    func network(isOnline: Bool) async {
        try? await run { [self] in
            guard let client else { return isPaused = !isOnline }
            switch (isPaused, isOnline) {
            case (false, false): ovpn_pause(client)
            case (true, true): ovpn_resume(client)
            case (false, true): ovpn_reconnect(client)
            case (true, false): break
            }
            isPaused = !isOnline
        }
    }

    /// Nothing if there is no connection, or if it has ended.
    func numbers() async -> Numbers? {
        try? await run { [self] in
            guard let client else { throw Problem.noSockets }
            var values: (Int64, Int64, Int64) = (0, 0, 0)
            let isThere = withUnsafeMutableBytes(of: &values) { ovpn_stats(client, $0.bindMemory(to: Int64.self).baseAddress) }
            guard isThere != 0 else { throw Problem.noSockets }
            return Numbers(received: values.0, sent: values.1, isConnected: values.2 != 0)
        }
    }

    func ending() async -> Ending? { try? await run { self.talk?.ending.withLock { $0 } } }

    private func end() {
        if let client { ovpn_stop(client) }
        // Only now, because its thread could still have been talking.
        (client, talk) = (nil, nil)
    }

    private func run<Result: Sendable>(_ work: @escaping @Sendable () throws -> Result) async throws -> Result {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Swift.Result { try work() }) } }
    }
}

extension Carrier.Talk {
    fileprivate static func of(_ context: UnsafeMutableRawPointer?) -> Carrier.Talk? { context.map { Unmanaged<Carrier.Talk>.fromOpaque($0).takeUnretainedValue() } }

    /// Without what comes along: addresses and the user's name are in there.
    fileprivate func heard(_ name: String, _ info: String, isFatal: Bool) {
        // All but the first are about something that only the user could type.
        let isLogin = ["AUTH_FAILED", "PEM_PASSWORD_FAIL", "DYNAMIC_CHALLENGE", "NEED_CREDS"].contains(name)
        log.add("\(LogBook.openVPN)\(name)", isError: isFatal)
        guard isFatal else { return }
        if name == "DYNAMIC_CHALLENGE" { log.add("The server also asks for a code, and Loopway can't ask for one yet", isError: true) }
        ending.withLock { $0 = $0 ?? (isLogin ? .login : name == "INACTIVE_TIMEOUT" ? .idle : .other) }
    }

    /// The library says a lot, with the server, the keys it was given and the routes. Only what
    /// helps when something goes wrong is taken.
    fileprivate func wrote(_ text: String) {
        for line in text.split(separator: "\n") {
            guard ["SSL Handshake:", "Client exception", "TLS Error", "Session invalidated", "Server poll timeout", "Transport Error", "EXCEPTION"].contains(where: line.hasPrefix) else { continue }
            log.add("\(LogBook.openVPN)\(Self.withoutPlaces(line).prefix(300))")
        }
    }

    /// "TCP connect error on '…' (…): Connection refused": where that was stays out, whether it is
    /// an address or a name.
    private static func withoutPlaces(_ line: Substring) -> Substring {
        guard let place = line.range(of: " on '"), let why = line.range(of: ": ", options: .backwards), why.lowerBound >= place.upperBound else { return line }
        return line[..<place.lowerBound] + line[why.lowerBound...]
    }
}

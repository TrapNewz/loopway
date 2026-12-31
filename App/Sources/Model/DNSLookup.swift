import Darwin
import Foundation
import LoopwayCore
import Synchronization

/// Finds the addresses of a name, asked through iOS like every app does.
enum DNSLookup {
    enum Problem: Error, Equatable {
        /// Not an address, and not `https://…` or `tls://…`.
        case wrong
        /// Nobody knows an address for this name, or there is no internet.
        case notFound(String)
    }

    /// What was typed, ready to be saved. Names are looked up now, because inside the tunnel
    /// nobody could answer that question yet.
    static func server(_ text: String) async throws(Problem) -> TypedDNS {
        guard let server = TypedDNS.read(text) else { throw .wrong }
        guard let host = server.host else { return server }
        #if targetEnvironment(simulator)
            let all: [String]? = ["192.0.2.53"]
        #else
            let all = await addresses(of: host, within: 6)
        #endif
        guard let found = all.flatMap(server.found) else { throw .notFound(host) }
        return found
    }

    /// IPv4 and IPv6. Nothing if there is no answer in time, or the task was cancelled.
    static func addresses(of name: String, within seconds: Double) async -> [String]? {
        let once = Once<[String]?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                once.begin(done)
                // The system's question can't be stopped. When time is up it ends by itself later,
                // and nobody listens anymore.
                DispatchQueue.global(qos: .userInitiated).async { once.end(ask(name)) }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) { once.end(nil) }
            }
        } onCancel: {
            once.end(nil)
        }
    }

    private static func ask(_ name: String) -> [String]? {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        // Otherwise each address comes once for every kind of socket.
        hints.ai_socktype = SOCK_STREAM
        var first: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &first) == 0 else { return nil }
        defer { freeaddrinfo(first) }
        var found: [String] = []
        var next = first
        while let entry = next {
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let info = entry.pointee
            if getnameinfo(info.ai_addr, info.ai_addrlen, &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 {
                found.append(String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))
            }
            next = info.ai_next
        }
        return found.isEmpty ? nil : found
    }
}

/// Whoever ends it first counts: the answer, the clock or a cancelled task.
private final class Once<Value: Sendable>: Sendable {
    private enum State {
        case new
        case waiting(CheckedContinuation<Value, Never>)
        case over(Value)
    }
    private let state = Mutex(State.new)

    func begin(_ done: CheckedContinuation<Value, Never>) {
        let early: Value? = state.withLock { state in
            if case .over(let value) = state { return value }
            state = .waiting(done)
            return nil
        }
        if let early { done.resume(returning: early) }
    }

    func end(_ value: Value) {
        let done: CheckedContinuation<Value, Never>? = state.withLock { state in
            let old = state
            if case .over = old { return nil }
            state = .over(value)
            if case .waiting(let done) = old { return done }
            return nil
        }
        done?.resume(returning: value)
    }
}

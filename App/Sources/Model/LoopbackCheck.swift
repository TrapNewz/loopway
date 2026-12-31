import Darwin
import Foundation

/// Tries the loopback the way a sideloading tool uses it: the app listens, and calls itself
/// at 10.7.0.1. It needs no answer from the VPN part, and nothing leaves the iPhone.
enum LoopbackCheck {
    enum Result: Equatable, Sendable {
        case works(milliseconds: Int)
        case failed(String)
    }

    static func run() async -> Result {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: check()) }
        }
    }

    private static func check() -> Result {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        let caller = socket(AF_INET, SOCK_STREAM, 0)
        defer {
            if listener >= 0 { close(listener) }
            if caller >= 0 { close(caller) }
        }
        guard listener >= 0, caller >= 0 else { return problem("socket") }

        // Any free port, on every address: the call arrives at the one of the tunnel.
        var own = address("0.0.0.0", port: 0)
        guard with(&own, { bind(listener, $0, $1) }) == 0, listen(listener, 1) == 0 else { return problem("listen") }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isNamed = withUnsafeMutablePointer(to: &own) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &length) }
        }
        guard isNamed == 0 else { return problem("port") }

        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        _ = fcntl(caller, F_SETFL, O_NONBLOCK)
        var target = address("10.7.0.1", port: own.sin_port)
        if with(&target, { connect(caller, $0, $1) }) != 0, errno != EINPROGRESS { return problem("call") }
        guard isReady(listener, POLLIN) else { return .failed("no call came back in 3 seconds") }
        let guest = accept(listener, nil, nil)
        guard guest >= 0 else { return problem("accept") }
        close(guest)
        return .works(milliseconds: max(1, Int((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000)))
    }

    private static func isReady(_ number: Int32, _ what: Int32) -> Bool {
        var waiting = pollfd(fd: number, events: Int16(what), revents: 0)
        return poll(&waiting, 1, 3000) == 1
    }

    private static func problem(_ step: String) -> Result { .failed("\(step): \(String(cString: strerror(errno)))") }

    /// `port` in the order of the network, as `getsockname` gives it.
    private static func address(_ text: String, port: in_port_t) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port
        inet_pton(AF_INET, text, &address.sin_addr)
        return address
    }

    private static func with(_ address: inout sockaddr_in, _ work: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { work($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }
}

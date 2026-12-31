import Darwin
import Foundation
import LoopwayCore

/// Tries the VPN without the extension's help: asks the DNS server inside the tunnel for the
/// root of all names. It can only answer if WireGuard has a connection.
enum VPNCheck {
    /// Milliseconds, or nothing without an answer in three seconds.
    static func run(_ settings: TunnelSettings, _ identity: Identity?) async -> Int? {
        guard let plan = identity.map({ NetworkPlan(settings: settings, identity: $0) }),
            // Not one at home, which is reached without the tunnel.
            let server = plan.dns.compactMap(IPRange.init).first(where: { address in
                !address.isIPv6 && plan.included.contains { $0.length == 32 && $0.address == address.address }
            })
        else { return nil }
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: ask(server.address)) }
        }
    }

    private static func ask(_ host: String) -> Int? {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(53).bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return nil }
        let number = socket(AF_INET, SOCK_DGRAM, 0)
        guard number >= 0 else { return nil }
        defer { close(number) }
        let isConnected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(number, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
        guard isConnected else { return nil }
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        // The first packets may be lost while WireGuard shakes hands.
        for _ in 0..<3 {
            let id = UInt16.random(in: 1...UInt16.max)
            // One question: the name servers (2) of the internet (1) for "".
            let question: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 1]
            guard send(number, question, question.count, 0) == question.count else { return nil }
            var waiting = pollfd(fd: number, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 1000) == 1 else { continue }
            var answer = [UInt8](repeating: 0, count: 1500)
            let count = recv(number, &answer, answer.count, 0)
            guard count >= 12 else { return nil }
            if answer[0] == question[0], answer[1] == question[1], answer[2] & 0x80 != 0 {
                return max(1, Int((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000))
            }
        }
        return nil
    }
}

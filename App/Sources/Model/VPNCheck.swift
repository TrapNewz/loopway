import Darwin
import Foundation
import LoopwayCore

/// Tries the VPN without the extension's help: asks the DNS server inside the tunnel for the
/// root of all names. It can only answer if WireGuard has a connection.
enum VPNCheck {
    typealias Result = LoopbackCheck.Result

    static func run(_ settings: TunnelSettings, _ identity: Identity?) async -> Result {
        guard let plan = identity.map({ NetworkPlan(settings: settings, identity: $0) }),
            // Not one at home, which is reached without the tunnel.
            let server = plan.dns.compactMap(IPRange.init).first(where: { address in
                !address.isIPv6 && plan.included.contains { $0.length == 32 && $0.address == address.address }
            })
        else { return .failed("no DNS server inside the tunnel to ask") }
        let own = Set(plan.addresses.map(\.address))
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: ask(server.address, own)) }
        }
    }

    private static func ask(_ host: String, _ own: Set<String>) -> Result {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(53).bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return problem("address") }
        let number = socket(AF_INET, SOCK_DGRAM, 0)
        guard number >= 0 else { return problem("socket") }
        defer { close(number) }
        let isConnected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(number, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
        guard isConnected else { return problem("route") }
        // An answer only counts if the question left from the address of the tunnel.
        var mine = sockaddr_in()
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isNamed = withUnsafeMutablePointer(to: &mine) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(number, $0, &size) == 0 }
        }
        guard isNamed, own.contains(String(cString: inet_ntoa(mine.sin_addr))) else { return .failed("traffic doesn't go into the tunnel") }
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        // The first packets may be lost while WireGuard shakes hands.
        for _ in 0..<3 {
            let id = UInt16.random(in: 1...UInt16.max)
            // One question: the name servers (2) of the internet (1) for "".
            let question: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 1]
            guard send(number, question, question.count, 0) == question.count else { return problem("send") }
            var waiting = pollfd(fd: number, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 1000) == 1 else { continue }
            var answer = [UInt8](repeating: 0, count: 1500)
            let count = recv(number, &answer, answer.count, 0)
            guard count >= 12 else { return problem("receive") }
            if answer[0] == question[0], answer[1] == question[1], answer[2] & 0x80 != 0 {
                return .works(milliseconds: max(1, Int((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000)))
            }
        }
        return .failed("no answer from inside it in 3 seconds")
    }

    private static func problem(_ step: String) -> Result { .failed("\(step): \(String(cString: strerror(errno)))") }
}

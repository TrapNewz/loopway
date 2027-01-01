import Darwin
import Foundation
import LoopwayCore

/// Tries the VPN, or the DNS alone, without the extension's help: asks the VPN's own DNS server inside the tunnel for
/// the root of all names. It can only answer if WireGuard has a connection. Which DNS the user
/// picked doesn't matter here: others may be encrypted, or reached without the tunnel.
enum VPNCheck {
    typealias Result = LoopbackCheck.Result

    /// `others` are all identities there are. When the extension says nothing, the app doesn't know
    /// which server it uses, but the iPhone knows which address it has in the tunnel.
    static func run(_ settings: TunnelSettings, _ identity: Identity?, among others: [Identity] = []) async -> Result {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: check(settings, identity, others)) }
        }
    }

    private static func check(_ settings: TunnelSettings, _ identity: Identity?, _ others: [Identity]) -> Result {
        guard settings.mode.hasVPN else {
            // Loopway itself answers in there. For most names it has to ask the chosen server first, and
            // a dead one takes longer than anyone waits here. For this one it doesn't, see `Tunnel/dns`.
            let plan = NetworkPlan(settings: settings, identity: nil)
            guard let server = plan.inside else { return .failed("no DNS here") }
            return ask(server, Set(plan.addresses.map(\.address)), Self.ours)
        }
        let phone = addresses()
        let mine = Set(phone.map(\.address))
        // An OpenVPN server gives the address, and only the VPN part hears it. For those it is what the
        // iPhone has in a tunnel. iOS's own tunnels only have addresses that lead nowhere else (`fe80`).
        let inside = Set(phone.filter { $0.way.hasPrefix("utun") && !$0.address.hasPrefix("fe80") }.map(\.address))
        let own = { (identity: Identity) in
            identity.openVPN != nil ? inside : Set(identity.addresses.compactMap(IPRange.init).compactMap { normal($0.address) })
        }
        // Several can have the same address: then the first one, which was named.
        let all = [identity].compactMap(\.self) + others
        guard let used = all.first(where: { !own($0).isDisjoint(with: mine) }) ?? all.first else { return .failed("no server to ask") }
        let plan = NetworkPlan(settings: settings, identity: used)
        guard let server = plan.inside ?? plan.insideIPv6 else { return .failed("no DNS server inside the tunnel to ask") }
        return ask(server, own(used))
    }

    /// Every address the iPhone has right now, and over which way.
    private static func addresses() -> [(way: String, address: String)] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var found: [(way: String, address: String)] = []
        var next = first
        while let entry = next {
            next = entry.pointee.ifa_next
            if let address = entry.pointee.ifa_addr, let text = written(address, socklen_t(address.pointee.sa_len)) { found.append((String(cString: entry.pointee.ifa_name), text)) }
        }
        return found
    }

    /// A name and a kind, as they are written in a question: the name servers (2) of "".
    private static let root: [UInt8] = [0, 0, 2]
    /// How this server can be reached encrypted (64).
    private static let ours: [UInt8] = ["_dns", "resolver", "arpa"].flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) } + [0, 0, 64]

    private static func ask(_ host: String, _ own: Set<String>, _ what: [UInt8] = root) -> Result {
        // An address in numbers, so nothing is looked up here.
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV
        hints.ai_socktype = SOCK_DGRAM
        var target: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "53", &hints, &target) == 0, let target else { return .failed("address") }
        defer { freeaddrinfo(target) }
        let number = socket(target.pointee.ai_family, SOCK_DGRAM, 0)
        guard number >= 0 else { return problem("socket") }
        defer { close(number) }
        guard connect(number, target.pointee.ai_addr, target.pointee.ai_addrlen) == 0 else { return problem("route") }
        // An answer only counts if the question left from the address of the tunnel.
        var mine = sockaddr_storage()
        var size = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let name = withUnsafeMutablePointer(to: &mine) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(number, $0, &size) == 0 ? written($0, size) : nil }
        }
        guard let name, own.contains(name) else { return .failed("traffic doesn't go into the tunnel") }
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let worked = { Result.works(milliseconds: max(1, Int((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000))) }
        // The same number every time: on a slow network the answer to the first question comes
        // after the second one was sent.
        let id = UInt16.random(in: 1...UInt16.max)
        // One question, about the internet (1).
        let question: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0] + what + [0, 1]
        // The first packets may be lost while WireGuard shakes hands.
        for _ in 0..<3 {
            guard send(number, question, question.count, 0) == question.count else { return errno == ECONNREFUSED ? worked() : problem("send") }
            var waiting = pollfd(fd: number, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 1000) == 1 else { continue }
            var answer = [UInt8](repeating: 0, count: 1500)
            let count = recv(number, &answer, answer.count, 0)
            // Someone in there says that they are no DNS server. So the way to them works.
            if count < 0, errno == ECONNREFUSED { return worked() }
            guard count >= 12 else { return problem("receive") }
            if answer[0] == question[0], answer[1] == question[1], answer[2] & 0x80 != 0 { return worked() }
        }
        return .failed("no answer from inside it in 3 seconds")
    }

    /// Written the same way as iOS does. A file can write IPv6 in many.
    private static func normal(_ address: String) -> String? {
        var bytes = in6_addr()
        guard address.contains(":") else { return address }
        guard inet_pton(AF_INET6, address, &bytes) == 1 else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        return text.withUnsafeMutableBufferPointer { inet_ntop(AF_INET6, &bytes, $0.baseAddress!, socklen_t(INET6_ADDRSTRLEN)).map { String(cString: $0) } }
    }

    private static func written(_ address: UnsafePointer<sockaddr>, _ size: socklen_t) -> String? {
        guard [AF_INET, AF_INET6].contains(Int32(address.pointee.sa_family)) else { return nil }
        var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, size, &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return text.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    private static func problem(_ step: String) -> Result { .failed("\(step): \(String(cString: strerror(errno)))") }
}

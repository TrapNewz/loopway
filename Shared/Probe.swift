import Darwin
import Foundation
import LoopwayCore
import Network

/// Measures how long the way to a server takes, outside the tunnel.
///
/// First with a normal ping. Where that gets no answer, with the time a TCP connection to
/// port 443 takes to be accepted or refused, which is one trip there and back as well.
enum Probe {
    struct Target: Sendable {
        var city: String
        var host: String
    }

    private static let atOnce = 8

    /// Milliseconds for each city that answered.
    static func measure(_ targets: [Target], over interface: NWInterface?) async -> [String: Double] {
        await withTaskGroup(of: (String, Double?).self) { group in
            var rest = targets.makeIterator()
            for _ in 0..<atOnce {
                if let target = rest.next() { group.addTask { (target.city, await time(target.host, interface)) } }
            }
            var result: [String: Double] = [:]
            for await (city, time) in group {
                if let time { result[city] = time }
                if !Task.isCancelled, let target = rest.next() {
                    group.addTask { (target.city, await self.time(target.host, interface)) }
                }
            }
            return result
        }
    }

    /// The way out that is not a tunnel.
    static func physicalInterface(of path: NWPath) -> NWInterface? {
        path.availableInterfaces.first { [.wifi, .cellular, .wiredEthernet].contains($0.type) }
    }

    /// The way out right now. The app needs it as much as the extension: when another VPN app is
    /// still on, everything that isn't bound goes through that one, and the cities near its
    /// server look quickest.
    static func wayOut() async -> NWInterface? {
        for monitor in [NWPathMonitor(prohibitedInterfaceTypes: [.other, .loopback]), NWPathMonitor()] {
            for await path in monitor {
                if let found = physicalInterface(of: path) { return found }
                // The first path is how things are. The next one would only come after a change.
                break
            }
        }
        return nil
    }

    private static func time(_ name: String, _ interface: NWInterface?) async -> Double? {
        // Looked up before the clock starts.
        guard case .address(let host) = await HostNames.address(of: name, over: interface, seconds: 1.5) else { return nil }
        let index = interface?.index
        let ping = await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: self.ping(host, index: index)) }
        }
        if let ping { return ping }
        return await connect(host, interface)
    }

    // MARK: Ping

    /// The middle one of three. Doesn't need special rights on iOS with this kind of socket.
    private static func ping(_ host: String, index: Int?) -> Double? {
        let isIPv6 = host.contains(":")
        let number = isIPv6 ? socket(AF_INET6, SOCK_DGRAM, IPPROTO_ICMPV6) : socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard number >= 0 else { return nil }
        defer { close(number) }
        if var index = index.map(UInt32.init) {
            let size = socklen_t(MemoryLayout<UInt32>.size)
            _ = isIPv6 ? setsockopt(number, IPPROTO_IPV6, IPV6_BOUND_IF, &index, size) : setsockopt(number, IPPROTO_IP, IP_BOUND_IF, &index, size)
        }
        guard isIPv6 ? connect6(number, host) : connect4(number, host) else { return nil }

        let identifier = UInt16.random(in: 1...UInt16.max)
        var times: [Double] = []
        for sequence in UInt16(0)..<3 {
            let request = Echo.request(identifier: identifier, sequence: sequence, isIPv6: isIPv6)
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            guard send(number, request, request.count, 0) == request.count else { return nil }
            while true {
                let passed = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000
                var waiting = pollfd(fd: number, events: Int16(POLLIN), revents: 0)
                guard passed < 900, poll(&waiting, 1, Int32(900 - passed)) == 1 else { break }
                let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                var buffer = [UInt8](repeating: 0, count: 1500)
                let count = recv(number, &buffer, buffer.count, 0)
                guard count > 0 else { return nil }
                if Echo.answer(Array(buffer[..<count]), identifier: identifier, isIPv6: isIPv6) == sequence {
                    times.append(Double(now - start) / 1_000_000)
                    break
                }
            }
            // One can get lost. Someone who misses two won't answer the third either.
            if times.isEmpty, sequence > 0 { return nil }
        }
        return Echo.typical(times)
    }

    private static func connect4(_ number: Int32, _ host: String) -> Bool {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return false }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(number, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
    }

    private static func connect6(_ number: Int32, _ host: String) -> Bool {
        var address = sockaddr_in6()
        address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address.sin6_family = sa_family_t(AF_INET6)
        guard inet_pton(AF_INET6, host, &address.sin6_addr) == 1 else { return false }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(number, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) == 0 }
        }
    }

    // MARK: TCP

    private static func connect(_ host: String, _ interface: NWInterface?) async -> Double? {
        let parameters = NWParameters.tcp
        // Or it would go through the tunnel and measure that.
        parameters.requiredInterface = interface
        parameters.prohibitedInterfaceTypes = [.other]
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 443, using: parameters)
        let answers = AsyncStream<Bool> { stream in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready, .waiting(.posix(.ECONNREFUSED)): stream.yield(true)
                case .failed, .cancelled, .waiting: stream.yield(false)
                default: return
                }
                stream.finish()
            }
        }
        let clock = ContinuousClock()
        let start = clock.now
        connection.start(queue: .global(qos: .userInitiated))
        let timeout = Task {
            try await Task.sleep(for: .seconds(1.5))
            connection.cancel()
        }
        defer {
            timeout.cancel()
            connection.cancel()
        }
        for await isAnswered in answers {
            let passed = clock.now - start
            return isAnswered ? Double(passed.components.seconds) * 1000 + Double(passed.components.attoseconds) / 1e15 : nil
        }
        return nil
    }
}

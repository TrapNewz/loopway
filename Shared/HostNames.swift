import Foundation
import LoopwayCore
import Network
import dnssd

/// Finds the address behind the name of a server, outside the tunnel.
///
/// While the tunnel is up, iOS sends every lookup into it. The one for a new server would then
/// wait for a connection that waits for this lookup. So the question goes out over Wi-Fi or mobile
/// data directly, to the DNS server of that network.
enum HostNames {
    static func isName(_ host: String) -> Bool { IPRange(host) == nil }

    struct Found: Sendable {
        var four: [String] = []
        var six: [String] = []
        /// Someone answered, also if the answer was that there is no address.
        var isAnswered = false

        /// WireGuard's own app takes IPv4 where both are there, so that is what most servers were
        /// tried with. In a network without IPv4 the other one is asked for first: such networks
        /// often make up an IPv6 address for servers that have none.
        func best(hasIPv4: Bool, without bad: String?) -> String? {
            let all = hasIPv4 ? four + six : six + four
            return all.first { $0 != bad } ?? all.first
        }
    }

    enum Answer: Sendable, Equatable {
        case address(String)
        /// The DNS server says that there is none.
        case none
        /// Nobody could be asked, which says nothing about the server.
        case silence
    }

    /// `bad` is an address that didn't work a moment ago. Another one is better, if there is one.
    static func address(of host: String, over interface: NWInterface?, without bad: String? = nil, seconds: Double = 4) async -> Answer {
        guard isName(host) else { return .address(host) }
        var isAnswered = false
        // If the network can't be asked directly, then the way iOS would. Before the start that is
        // the same, and while another server is connected it works through that one.
        let ways: [(index: UInt32?, seconds: Double)] = [(interface.map { UInt32($0.index) }, seconds), (0, seconds * 0.75)]
        for (index, seconds) in ways {
            guard let index, !Task.isCancelled else { continue }
            let found = await Lookup().ask(host, over: index, seconds: seconds)
            if let best = found.best(hasIPv4: hasIPv4(interface), without: bad) { return .address(best) }
            isAnswered = isAnswered || found.isAnswered
        }
        return isAnswered ? .none : .silence
    }

    /// Whether this network gave the phone an IPv4 address. Some mobile networks only have IPv6.
    private static func hasIPv4(_ interface: NWInterface?) -> Bool {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard let interface, getifaddrs(&first) == 0 else { return true }
        defer { freeifaddrs(first) }
        var next = first
        while let entry = next {
            next = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                String(cString: entry.pointee.ifa_name) == interface.name
            else { continue }
            let number = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            // 169.254.x.x is what the phone calls itself when nobody gave it one.
            if number >> 16 != 0xA9FE { return true }
        }
        return false
    }
}

/// One question. Everything in here is only touched on its queue.
private final class Lookup: @unchecked Sendable {
    private let queue = DispatchQueue(label: "loopway.names")
    private var service: DNSServiceRef?
    private var done: CheckedContinuation<HostNames.Found, Never>?
    private var found = HostNames.Found()
    /// How often the answer was "none", for one of the two kinds.
    private var refusals = 0
    private var isOver = false

    func ask(_ name: String, over index: UInt32, seconds: Double) async -> HostNames.Found {
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in queue.async { self.begin(name, index, seconds, done) } }
        } onCancel: {
            queue.async { self.finish() }
        }
    }

    private func begin(_ name: String, _ index: UInt32, _ seconds: Double, _ done: CheckedContinuation<HostNames.Found, Never>) {
        guard !isOver else { return done.resume(returning: found) }
        self.done = done
        // Who asks waits for `finish`, so this object is there as long as answers can come.
        let context = Unmanaged.passUnretained(self).toOpaque()
        let code = DNSServiceGetAddrInfo(
            &service, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), index,
            DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6), name,
            { _, flags, _, code, _, address, _, context in
                guard let context else { return }
                Unmanaged<Lookup>.fromOpaque(context).takeUnretainedValue().heard(flags, code, address)
            }, context)
        guard Int(code) == kDNSServiceErr_NoError, let service, Int(DNSServiceSetDispatchQueue(service, queue)) == kDNSServiceErr_NoError else { return finish() }
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.finish() }
    }

    private func heard(_ flags: DNSServiceFlags, _ code: DNSServiceErrorType, _ address: UnsafePointer<sockaddr>?) {
        guard !isOver else { return }
        if Int(code) == kDNSServiceErr_NoError {
            guard flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, let address, let text = Self.text(address) else { return }
            let isFirst = found.four.isEmpty && found.six.isEmpty
            found.isAnswered = true
            if text.contains(":") { found.six.append(text) } else { found.four.append(text) }
            // The other kind usually comes right after. It isn't worth a long wait.
            if isFirst { queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.finish() } }
        } else if Int(code) == kDNSServiceErr_NoSuchRecord || Int(code) == kDNSServiceErr_NoSuchName {
            found.isAnswered = true
            refusals += 1
        } else {
            return finish()
        }
        let kinds = (found.four.isEmpty ? 0 : 1) + (found.six.isEmpty ? 0 : 1)
        if refusals + kinds >= 2, flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0 { finish() }
    }

    private func finish() {
        isOver = true
        if let service { DNSServiceRefDeallocate(service) }
        service = nil
        done?.resume(returning: found)
        done = nil
    }

    private static func text(_ address: UnsafePointer<sockaddr>) -> String? {
        var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        let shown = text.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        // One of the network itself has the name of the interface behind it.
        return IPRange(shown) == nil ? nil : shown
    }
}

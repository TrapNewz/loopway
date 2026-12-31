import Foundation
import Testing

@testable import LoopwayCore

/// Files of any provider, and of a server at home.
@Suite struct NetworkTests {
    private func made(_ addresses: [String] = ["10.2.0.2/32"], dns: [String] = ["10.2.0.1"], mtu: Int? = nil, allowed: [String]? = nil) -> Identity {
        Identity(key: SecretKey(base64: Made.key("p"))!, addresses: addresses, dns: dns, mtu: mtu, allowed: allowed)
    }

    private func plan(_ identity: Identity, _ mode: Mode = .vpnAndLoopback, home: Bool = true, dns: DNSChoice = DNSChoice()) -> NetworkPlan {
        var settings = TunnelSettings()
        (settings.mode, settings.allowsLocalNetwork, settings.dns) = (mode, home, dns)
        return NetworkPlan(settings: settings, identity: identity)
    }

    private func texts(_ ranges: [IPRange]) -> [String] { ranges.map { "\($0.address)/\($0.length)" } }

    /// The route iOS would take: the most exact one.
    private func isInside(_ plan: NetworkPlan, _ address: String) -> Bool {
        let best = { (ranges: [IPRange]) in ranges.filter { $0.contains(address) }.map(\.length).max() ?? -1 }
        return best(plan.included) > best(plan.excluded)
    }

    /// Whether WireGuard sends it on.
    private func isCarried(_ plan: NetworkPlan, _ address: String) -> Bool { isInside(plan, address) && plan.carried.contains { $0.contains(address) } }

    // MARK: Everything

    @Test func manyWaysToSayEverything() {
        let both = ["10.2.0.2/32", "fd00:1::2/128"]
        let usual = plan(made(both))
        for allowed in [["0.0.0.0/0", "::/0"], ["0.0.0.0/0", "::0/0"], ["0.0.0.0/1", "128.0.0.0/1", "::/1", "8000::/1"], ["10.0.0.1/0", "::/0", "192.0.2.0/24"], [], ["nonsense"]] {
            #expect(made(both, allowed: allowed).takesInternet)
            #expect(plan(made(both, allowed: allowed)) == usual, "\(allowed)")
        }
        #expect(made(allowed: ["0.0.0.0/0"]).takesInternet && made(["fd00:1::2/128"], allowed: ["2000::/3"]).takesInternet)
        #expect(!made(allowed: ["10.8.0.0/24"]).takesInternet && !made(allowed: ["10.8.0.0/24", "fd00:8::/64"]).takesInternet)
        // One half is not everything.
        #expect(!made(allowed: ["0.0.0.0/1"]).takesInternet)
    }

    /// Some lists are everything without the networks at home, in dozens of pieces.
    @Test func everythingWithoutSome() {
        let list = ["0.0.0.0/5", "8.0.0.0/7", "11.0.0.0/8", "12.0.0.0/6", "16.0.0.0/4", "32.0.0.0/3", "64.0.0.0/2", "128.0.0.0/3", "160.0.0.0/5", "168.0.0.0/6",
            "172.0.0.0/12", "172.32.0.0/11", "172.64.0.0/10", "172.128.0.0/9", "173.0.0.0/8", "174.0.0.0/7", "176.0.0.0/4", "192.0.0.0/9", "192.128.0.0/11",
            "192.160.0.0/13", "192.169.0.0/16", "192.170.0.0/15", "192.172.0.0/14", "192.176.0.0/12", "192.192.0.0/10", "193.0.0.0/8", "194.0.0.0/7", "196.0.0.0/6", "200.0.0.0/5", "208.0.0.0/4"]
        let identity = made(allowed: list)
        #expect(identity.takesInternet)
        for home in [true, false] {
            let plan = plan(identity, home: home)
            #expect(isCarried(plan, "203.0.113.9") && !isInside(plan, "192.168.1.2") && !isInside(plan, "10.0.0.1"))
            // Its DNS is in one of them, but only there in the VPN.
            #expect(plan.dns == ["10.2.0.1"] && isCarried(plan, "10.2.0.1") && isInside(plan, NetworkPlan.loopback))
            // No other way out for IPv6.
            #expect(isInside(plan, "2001:db8::1") && !isCarried(plan, "2001:db8::1"))
        }
    }

    /// With IPv4 alone in the tunnel, every website with IPv6 would see the phone's own address.
    @Test func nothingGoesAround() {
        for allowed in [nil, ["0.0.0.0/0"], ["0.0.0.0/0", "::/0"]] as [[String]?] {
            let four = plan(made(allowed: allowed))
            #expect(texts(four.addresses) == ["10.2.0.2/32", "\(NetworkPlan.ownIPv6)/128"], "\(allowed ?? [])")
            #expect(isInside(four, "2001:db8::1") && !isCarried(four, "2001:db8::1") && isCarried(four, "203.0.113.9"))
            #expect(texts(four.carried) == ["0.0.0.0/0"])
        }
        // An address, but no network for it.
        let both = plan(made(["10.2.0.2/32", "fd00:1::2/128"], allowed: ["0.0.0.0/0"]))
        #expect(isInside(both, "2001:db8::1") && !isCarried(both, "2001:db8::1") && both.addresses.count == 2)
        // The other way around, and the loopback still has an address to answer to.
        let six = plan(made(["fd00:1::2/128"], dns: ["fd00:1::1"]))
        #expect(texts(six.addresses) == ["fd00:1::2/128", "10.7.0.0/32"] && six.dns == ["fd00:1::1"])
        #expect(isInside(six, "203.0.113.9") && !isCarried(six, "203.0.113.9") && isCarried(six, "2001:db8::1"))
        #expect(six.inside == nil && six.insideIPv6 == "fd00:1::1" && isInside(six, NetworkPlan.loopback))
    }

    // MARK: Only some networks

    @Test func aServerAtHome() {
        let identity = made(["10.8.0.2/24"], dns: [], allowed: ["10.8.0.0/24", "192.168.1.0/24"])
        for home in [true, false] {
            let plan = plan(identity, home: home)
            #expect(texts(plan.included) == ["10.8.0.0/24", "192.168.1.0/24", "10.7.0.1/32"] && plan.excluded.isEmpty)
            #expect(texts(plan.carried) == ["10.8.0.0/24", "192.168.1.0/24"])
            // No DNS: the phone's own goes on. No IPv6 either, that goes around like everything.
            #expect(plan.dns.isEmpty && plan.inside == nil && plan.insideIPv6 == nil && texts(plan.addresses) == ["10.8.0.2/24"])
        }
        #expect(!isInside(plan(identity, .vpnOnly), NetworkPlan.loopback))
    }

    /// The router at home as DNS, also when it isn't in the list of networks.
    @Test func dnsAtTheOtherEnd() {
        let listed = plan(made(["10.8.0.2/32"], dns: ["192.168.1.1"], allowed: ["192.168.1.0/24"]))
        #expect(listed.dns == ["192.168.1.1"] && listed.inside == "192.168.1.1" && isCarried(listed, "192.168.1.1"))
        #expect(texts(listed.included) == ["192.168.1.0/24", "10.7.0.1/32"])
        let neighbour = plan(made(["10.8.0.2/24"], dns: ["10.8.0.1"], allowed: ["192.168.1.0/24"]))
        #expect(neighbour.inside == "10.8.0.1" && isCarried(neighbour, "10.8.0.1"))
        // One of the internet is asked without the VPN, whoever chose it.
        let other = plan(made(["10.8.0.2/24"], dns: ["9.9.9.9"], allowed: ["10.8.0.0/24"]))
        #expect(other.dns == ["9.9.9.9"] && other.inside == nil && !isInside(other, "9.9.9.9"))
        let chosen = plan(made(["10.8.0.2/24"], dns: ["10.8.0.1"], allowed: ["10.8.0.0/24"]), dns: DNSChoice(overrides: true, server: .known(.google)))
        #expect(chosen.dns.first == "8.8.8.8" && !isInside(chosen, "8.8.8.8") && chosen.inside == "10.8.0.1")
    }

    /// Everything through the server at home: whoever is there is part of it.
    @Test func neighboursInTheVPN() {
        let plan = plan(made(["10.66.66.2/24"], dns: ["10.66.66.1"]))
        #expect(isCarried(plan, "10.66.66.7") && !isInside(plan, "10.0.0.7") && isCarried(plan, "10.66.66.1"))
        #expect(texts(plan.included) == ["0.0.0.0/0", "::/0", "10.66.66.0/24", "10.66.66.1/32", "10.7.0.1/32"])
    }

    /// The server filters names itself, and the user typed its address. The networks at home are
    /// left out in the file, but this one isn't one of them.
    @Test func dnsTypedAtTheServer() {
        let list = ["0.0.0.0/5", "8.0.0.0/7", "11.0.0.0/8", "12.0.0.0/6", "16.0.0.0/4", "32.0.0.0/3", "64.0.0.0/2", "128.0.0.0/1"]
        let plan = plan(made(["10.66.66.2/24"], dns: ["9.9.9.9"], allowed: list), dns: DNSChoice(custom: ["10.66.66.1"]))
        #expect(plan.dns == ["10.66.66.1"] && isCarried(plan, "10.66.66.1") && !isInside(plan, "10.0.0.7"))
    }

    /// One network at home and all of IPv6: its own network looks like one at home, and isn't.
    @Test func allOfIPv6AndOneNetwork() {
        let identity = made(["10.8.0.2/24", "fd00:8::2/64"], dns: ["fd00:8::1"], allowed: ["10.8.0.0/24", "::/0"])
        let plan = plan(identity)
        #expect(!identity.takesInternet && plan.dns == ["fd00:8::1"] && isCarried(plan, "fd00:8::1") && isCarried(plan, "fd00:8::7"))
        #expect(isCarried(plan, "2001:db8::1") && !isInside(plan, "fd00:9::1") && !isInside(plan, "203.0.113.9"))
    }

    @Test func theLoopbackHasTheirAddress() {
        // Common in guides for servers at home. The loopback keeps the one address.
        let shared = plan(made(["10.7.0.2/24"], dns: ["10.7.0.1", "9.9.9.9"], allowed: ["0.0.0.0/0"]))
        #expect(shared.dns == ["9.9.9.9"] && shared.inside == "9.9.9.9" && isInside(shared, "10.7.0.1"))
        #expect(plan(made(["10.7.0.2/24"], dns: ["10.7.0.1"]), .vpnOnly).dns == ["10.7.0.1"])
        // The phone itself is called like that.
        #expect(!plan(made(["10.7.0.1/32"])).included.contains(IPRange("10.7.0.1/32")!))
    }

    // MARK: DNS

    /// Without a server in the file it was one that only a single provider has.
    @Test func noDNSInTheFile() {
        let plan = plan(made(dns: []))
        #expect(plan.dns == ["9.9.9.9", "149.112.112.112"] && plan.inside == "9.9.9.9" && isCarried(plan, "9.9.9.9"))
        #expect(self.plan(made(["fd00:1::2/128"], dns: [])).dns == ["2620:fe::fe", "2620:fe::9"])
        // The one it was made for keeps it.
        #expect(self.plan(made(["10.99.1.2/32", "fc00:bbbb:bbbb:bb01::2/128"], dns: [])).dns == ["10.64.0.1"])
        // What the tunnel can't reach isn't asked.
        #expect(self.plan(made(dns: ["fd00:1::1", "10.2.0.1"])).dns == ["10.2.0.1"])
        #expect(self.plan(made(dns: ["fd00:1::1"])).dns == ["9.9.9.9", "149.112.112.112"])
    }

    /// The filters are addresses that only one provider has. Elsewhere nothing would be found.
    @Test func filtersOfAnotherProvider() {
        let filters = DNSChoice(ads: true, trackers: true)
        #expect(plan(made(), dns: filters).dns == ["10.2.0.1"] && !made().hasFilters)
        #expect(plan(made(dns: ["10.64.0.1"]), dns: filters).dns == ["100.64.0.3"])
        #expect(plan(made(dns: ["100.64.0.7"]), dns: filters).dns == ["100.64.0.3"])
        #expect(plan(made(["10.99.1.2/32", "fc00:bbbb:bbbb:bb01::2/128"], dns: ["9.9.9.9"]), dns: filters).dns == ["100.64.0.3"])
    }

    // MARK: Sizes

    @Test func sizes() {
        // Never more than every network can carry, whatever the file says.
        for mtu in [nil, 1280, 1420, 1500, 9000] as [Int?] { #expect(plan(made(mtu: mtu)).mtu == 1280) }
        // iOS turns IPv6 off below 1280, and then it would go around the VPN.
        #expect(plan(made(mtu: 1200)).mtu == 1280)
        #expect(plan(made(["10.8.0.2/24"], mtu: 1200, allowed: ["10.8.0.0/24"])).mtu == 1200)
        #expect(plan(made(["10.8.0.2/24"], mtu: 0, allowed: ["10.8.0.0/24"])).mtu == 576)
    }

    @Test func fewerNetworks() {
        let merged = { (texts: [String]) in self.texts(IPRange.merged(texts.compactMap(IPRange.init))) }
        #expect(merged(["10.0.0.5/24", "10.0.0.0/25", "10.0.1.0/24"]) == ["10.0.0.0/23"])
        #expect(merged(["192.0.2.0/25", "192.0.2.128/26", "192.0.2.192/26", "2001:db8::/33", "2001:db8:8000::/33"]) == ["192.0.2.0/24", "2001:db8::/32"])
        #expect(merged(["10.0.1.0/24", "10.0.2.0/24"]) == ["10.0.1.0/24", "10.0.2.0/24"])
        #expect(merged([]) == [] && merged(["0.0.0.0/0", "10.0.0.0/8"]) == ["0.0.0.0/0"])
    }

    /// Lists of whole countries have thousands.
    @Test func manyNetworks() {
        var dice = Dice(state: 7)
        let list = (0..<8000).map { _ in "\(Int.random(in: 1...223, using: &dice)).\(Int.random(in: 0...255, using: &dice)).\(Int.random(in: 0...255, using: &dice)).0/\(Int.random(in: 12...24, using: &dice))" }
        let (all, merged) = (list.compactMap(IPRange.init), IPRange.merged(list.compactMap(IPRange.init)))
        #expect(merged.count < all.count)
        for _ in 0..<200 {
            let address = "\(Int.random(in: 1...223, using: &dice)).\(Int.random(in: 0...255, using: &dice)).\(Int.random(in: 0...255, using: &dice)).9"
            #expect(all.contains { $0.contains(address) } == merged.contains { $0.contains(address) }, "\(address)")
        }
    }
}

/// What the tunnel gets, and which servers stand in for each other.
@Suite struct PayloadTests {
    private let whole = Identity(key: SecretKey(base64: Made.key("p"))!, addresses: ["10.2.0.2/32"], dns: [])
    private let home = Identity(key: SecretKey(base64: Made.key("h"))!, addresses: ["10.8.0.2/24"], dns: [], presharedKey: SecretKey(base64: Made.key("x"))!, allowed: ["10.8.0.0/24"])

    private func server(_ id: String, _ identity: Int?, place: String? = nil) -> Server {
        Server(id: id, publicKey: Made.key("s"), host: "192.0.2.1", port: 51820, identity: identity, place: place)
    }

    private func payload(_ choice: Choice, _ servers: [Server], blocks: Bool = true) -> Payload {
        var settings = TunnelSettings()
        settings.blocksWithoutVPN = blocks
        return Payload(identities: [whole, home], servers: servers, settings: settings, choice: choice)
    }

    @Test func homeIsNoReplacementForTheVPN() {
        let all = [server("ca-mtr-wg-001", 0), server("home", 1, place: "ca-mtr"), server("us-lax-wg-001", 0), server("lost", 7)]
        for choice in [Choice.smart, .country("ca"), .city("ca-mtr"), .server("ca-mtr-wg-001"), .server("gone")] {
            #expect(payload(choice, all).usable.map(\.id) == ["ca-mtr-wg-001", "us-lax-wg-001"], "\(choice)")
        }
        #expect(payload(.server("home"), all).usable.map(\.id) == ["home"])
        // If there is nothing else, that is what was wanted.
        #expect(payload(.smart, [all[1]]).usable.map(\.id) == ["home"])
        // Without one like that, all count that have a key.
        let plain = Payload(identities: [whole], servers: [all[0], all[2], all[3]], settings: TunnelSettings(), choice: .smart)
        #expect(plain.usable.map(\.id) == ["ca-mtr-wg-001", "us-lax-wg-001"])
    }

    @Test func blockingLeavesTheInternetAlone() {
        let all = [server("ca-mtr-wg-001", 0), server("home", 1, place: "zz")]
        #expect(payload(.smart, all).cutsOff && !payload(.server("home"), all).cutsOff && !payload(.smart, all, blocks: false).cutsOff)
        var alone = payload(.smart, all)
        alone.settings.mode = .loopbackOnly
        #expect(!alone.cutsOff)
        // Nothing imported, or nothing fits: better too careful.
        #expect(payload(.smart, []).cutsOff)
    }

    /// The copy the extension kept before 0.3.0, as 0.2.1 wrote it. iOS may start with it before
    /// the app was opened once.
    @Test func aCopyFromBefore() throws {
        let text = """
            {"choice":{"city":{"_0":"ca-mtr"}},"facts":{},"identity":{"addresses":["10.99.1.2\\/32"],"dns":["10.64.0.1"],"key":"\(Made.key("p"))"},"latencies":{},"seed":7,\
            "servers":[{"host":"192.0.2.1","id":"ca-mtr-wg-001","port":51820,"publicKey":"\(Made.key("s"))"}],\
            "settings":{"allowsLocalNetwork":true,"blocksWithoutVPN":false,"dns":{"ads":false,"custom":[],"malware":false,"trackers":false},"mode":"vpnAndLoopback"}}
            """
        let old = try JSONDecoder().decode(Payload.self, from: Data(text.utf8))
        #expect(old.identities == nil && old.usable.map(\.id) == ["ca-mtr-wg-001"] && old.servers[0].city == "ca-mtr")
        #expect(old.identity(for: old.servers[0])?.key.base64 == Made.key("p") && old.identity(for: nil) == old.identity)
        #expect(NetworkPlan(settings: old.settings, identity: old.identity).dns == ["10.64.0.1"])
    }

    @Test func eachServerHasItsOwn() throws {
        let all = payload(.smart, [server("a", 0), server("b", 1), server("c", nil), server("d", 2)])
        let back = try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(all))
        #expect(back.servers.map { back.identity(for: $0) } == [whole, home, whole, nil])
        #expect(!"\(back)".contains(Made.key("x")))
    }
}

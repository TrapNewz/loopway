import Foundation
import Testing

@testable import LoopwayCore

@Suite struct DNSTests {
    private let identity = Identity(key: SecretKey(base64: Made.key("p"))!, addresses: ["10.99.1.2/32", "fc00:bbbb::2/128"], dns: ["10.64.0.1"])
    private let four = Identity(key: SecretKey(base64: Made.key("p"))!, addresses: ["10.99.1.2/32"], dns: ["10.64.0.1"])

    private func plan(_ dns: DNSChoice, _ identity: Identity? = nil, home: Bool = true) -> NetworkPlan {
        var settings = TunnelSettings()
        (settings.dns, settings.allowsLocalNetwork) = (dns, home)
        return NetworkPlan(settings: settings, identity: identity ?? self.identity)
    }

    private func has(_ plan: NetworkPlan, _ address: String) -> Bool { plan.included.contains(IPRange(address)!) }

    // MARK: What people type

    @Test func plainAddresses() {
        #expect(TypedDNS.read("9.9.9.9") == TypedDNS(kind: .plain, addresses: ["9.9.9.9"]))
        #expect(TypedDNS.read(" 1.1.1.1, 2606:4700:4700::1111\n") == TypedDNS(kind: .plain, addresses: ["1.1.1.1", "2606:4700:4700::1111"]))
        #expect(TypedDNS.read("1.1.1.1 1.1.1.1")?.addresses == ["1.1.1.1"])
        // Copied from a website, with a space that doesn't break lines.
        #expect(TypedDNS.read("9.9.9.9\u{a0}")?.addresses == ["9.9.9.9"])
        #expect(TypedDNS.read("1.1.1.1 1.1.1.2 1.1.1.3 1.1.1.4")?.addresses.count == 4)
    }

    @Test func encryptedServers() throws {
        let https = try #require(TypedDNS.read("https://dns.example/dns-query"))
        #expect(https == TypedDNS(kind: .https(URL(string: "https://dns.example/dns-query")!), addresses: []))
        #expect(https.host == "dns.example")
        for text in ["tls://dns.example", "dns.example", "TLS://DNS.Example", "dns.example.", "tls://dns.example:853", "tls://dns.example/"] {
            #expect(TypedDNS.read(text) == TypedDNS(kind: .tls(host: "dns.example"), addresses: []), "\(text)")
        }
        // The way the standard writes it, with a place for the question.
        #expect(TypedDNS.read("https://dns.example/dns-query{?dns}") == https)
        #expect(TypedDNS.read("HTTPS://dns.example:443/dns-query") == https)
        #expect(TypedDNS.read("https://dns.example:8443/a/b")?.kind == .https(URL(string: "https://dns.example:8443/a/b")!))
        // With an address in it there is nothing to look up.
        #expect(TypedDNS.read("https://1.1.1.1/dns-query")?.addresses == ["1.1.1.1"])
        #expect(TypedDNS.read("https://[2606:4700:4700::1111]/dns-query")?.addresses == ["2606:4700:4700::1111"])
        #expect(TypedDNS.read("https://1.1.1.1/dns-query")?.host == nil)
    }

    @Test func everythingElseIsRefused() {
        for bad in [
            "", " ", "dns", "localhost", "1.1.1", "1.1.1.1/32", "1.1.1.1:53", "1.1.1.1 dns.example", "1.1.1.1 1.1.1.2 1.1.1.3 1.1.1.4 1.1.1.5",
            "http://dns.example/dns-query", "quic://dns.example", "sdns://AgcAAAAAAAAAAAA", "udp://1.1.1.1", "https://", "https:///dns-query", "https:dns.example", "tls://", "://dns.example",
            "https://user@dns.example/dns-query", "https://user:pass@dns.example/", "https://@dns.example/", "tls://me@dns.example", "https://dns.example\\@evil.example/",
            "https://dns.example:0/", "https://dns.example:99999/", "https://dns.example:-1/", "https://dns.example:x/", "https://dns.example:/", "tls://dns.example:443", "tls://dns.example:",
            "https://dns.example/?token=1", "https://dns.example/#x", "https://dns.example/{x}", "https://dns.example/a b", "https://dns.example/\u{e9}", "https://dns.example/%zz",
            "tls://dns.example/path", "tls://1.1.1.1", "tls://dns..example", "-dns.example", "dns-.example", "d\u{fc}ns.example", "dns_x.example", "dns.example,dns2.example", "dns.123",
            String(repeating: "a", count: 64) + ".example", "https://dns.example/" + String(repeating: "a", count: 600),
            // Addresses where no DNS server can be, the loopback's own included.
            "0.0.0.0", "127.0.0.1", "224.0.0.251", "255.255.255.255", "::", "::1", "ff02::fb", "fe80::1", "fe80::1%en0", "::ffff:1.1.1.1", "10.7.0.1", "https://127.0.0.1/dns-query",
        ] { #expect(TypedDNS.read(bad) == nil, "\(bad.prefix(60))") }
    }

    @Test func typedIsShownAsTyped() {
        for text in ["1.1.1.1, 9.9.9.9", "https://dns.example/dns-query", "tls://dns.example"] {
            #expect(TypedDNS.read(text)?.text == text)
        }
        #expect(DNSServer.known(.quad9).name == "Quad9" && DNSServer.typed(TypedDNS.read("dns.example")!).name == "tls://dns.example")
        #expect(DNSServer.nextDNS(NextDNS.Resolver(profile: "abc123")!).name == "NextDNS")
    }

    @Test func whatALookupFound() {
        let server = TypedDNS.read("dns.example")!
        // Two of each kind are enough, and none that can't be a server: some filters answer with zeros.
        let all = ["fe80::1%en0", "2001:db8::1", "192.0.2.1", "0.0.0.0", "64:ff9b::c000:201", "192.0.2.1", "192.0.2.2", "192.0.2.3", "2001:db8::2", "2001:db8::3"]
        #expect(server.found(all) == TypedDNS(kind: .tls(host: "dns.example"), addresses: ["192.0.2.1", "192.0.2.2", "2001:db8::1", "2001:db8::2"]))
        #expect(server.found(["192.0.2.1"])?.addresses == ["192.0.2.1"] && server.found(["0.0.0.0", "::"]) == nil && server.found([]) == nil)
    }

    // MARK: Known services

    @Test func knownServices() {
        for known in KnownDNS.allCases {
            #expect(known.addresses.count == 4 && known.addresses.allSatisfy(TypedDNS.isUsable), "\(known)")
            #expect(TypedDNS.read(known.url.absoluteString)?.kind == .https(known.url) && TypedDNS.read(known.host)?.kind == .tls(host: known.host))
            let https = plan(DNSChoice(overrides: true, server: .known(known)))
            #expect(https.dns == known.addresses && https.dnsKind == .https(known.url))
            #expect(plan(DNSChoice(overrides: true, server: .known(known), way: .tls)).dnsKind == .tls(host: known.host))
        }
    }

    @Test func nextDNS() {
        let server = DNSServer.nextDNS(NextDNS.Resolver(profile: "abc123")!)
        let https = plan(DNSChoice(overrides: true, server: server))
        #expect(https.dnsKind == .https(URL(string: "https://dns.nextdns.io/abc123/Loopway")!))
        #expect(https.dns == ["45.90.28.0", "45.90.30.0", "2a07:a8c0::", "2a07:a8c1::"])
        #expect(plan(DNSChoice(overrides: true, server: server, way: .tls)).dnsKind == .tls(host: "abc123.dns.nextdns.io"))
    }

    // MARK: The override

    @Test func offMeansTheVPNsOwn() {
        let server = DNSServer.known(.google)
        #expect(plan(DNSChoice(custom: ["9.9.9.9"], overrides: false, server: server)) == plan(DNSChoice()))
        #expect(plan(DNSChoice(ads: true, overrides: false, server: server)) == plan(DNSChoice(ads: true)))
        #expect(plan(DNSChoice(server: server)) == plan(DNSChoice()))
        #expect(plan(DNSChoice()).dnsKind == .plain)
    }

    @Test func nothingValidNeverMeansNone() {
        let broken: [DNSServer] = [
            .typed(TypedDNS(kind: .plain, addresses: [])), .typed(TypedDNS(kind: .plain, addresses: ["nonsense", "1.1.1.1/8"])),
            .typed(TypedDNS(kind: .tls(host: "dns.example"), addresses: [])), .typed(TypedDNS(kind: .tls(host: ""), addresses: ["1.1.1.1"])),
            .typed(TypedDNS(kind: .https(URL(string: "http://dns.example/")!), addresses: ["1.1.1.1"])),
            .typed(TypedDNS(kind: .https(URL(string: "https:dns")!), addresses: ["1.1.1.1"])),
        ]
        for server in broken.map(Optional.init) + [nil] {
            let plan = plan(DNSChoice(overrides: true, server: server))
            #expect(plan.dns == ["10.64.0.1"] && plan.dnsKind == .plain, "\(String(describing: server))")
        }
    }

    @Test func whatWasPickedLastWins() {
        let dns = DNSChoice(ads: true, custom: ["9.9.9.9"], overrides: true, server: .known(.cloudflare))
        #expect(plan(dns).dnsKind == .https(KnownDNS.cloudflare.url) && dns.servers(usual: []) == KnownDNS.cloudflare.addresses)
    }

    // MARK: Routes

    @Test func everyServerHasARouteIntoTheTunnel() {
        for server in [DNSServer.known(.quad9), .nextDNS(NextDNS.Resolver(profile: "abc123")!), .typed(TypedDNS(kind: .plain, addresses: ["9.9.9.9", "2620:fe::fe"]))] {
            let plan = plan(DNSChoice(overrides: true, server: server))
            for address in plan.dns { #expect(has(plan, address), "\(address)") }
            #expect(has(plan, "10.7.0.1/32") && has(plan, "0.0.0.0/0") && has(plan, "::/0"))
            #expect(Set(plan.included).count == plan.included.count)
        }
    }

    /// Without an address of that kind in the tunnel, those lookups would go around it.
    @Test func noIPv6WithoutIPv6() {
        #expect(plan(DNSChoice(overrides: true, server: .known(.quad9)), four).dns == ["9.9.9.9", "149.112.112.112"])
        let only = plan(DNSChoice(overrides: true, server: .typed(TypedDNS(kind: .plain, addresses: ["2620:fe::fe"]))), four)
        #expect(only.dns == ["10.64.0.1"] && only.dnsKind == .plain)
        // At home it is reached without the tunnel.
        #expect(plan(DNSChoice(overrides: true, server: .typed(TypedDNS(kind: .plain, addresses: ["fd00::53"]))), four).dns == ["fd00::53"])
        #expect(plan(DNSChoice(overrides: true, server: .typed(TypedDNS(kind: .plain, addresses: ["fd00::53"]))), four, home: false).dns == ["10.64.0.1"])
    }

    @Test func atHomeAroundTheTunnel() {
        for kind in [TypedDNS.Kind.plain, .tls(host: "dns.example"), .https(URL(string: "https://dns.example/dns-query")!)] {
            let dns = DNSChoice(overrides: true, server: .typed(TypedDNS(kind: kind, addresses: ["192.168.1.2"])))
            #expect(plan(dns).dns == ["192.168.1.2"] && !has(plan(dns), "192.168.1.2"))
            #expect(has(plan(dns, home: false), "192.168.1.2"))
        }
        // This one only looks like one at home: it's the VPN's own.
        var two = identity
        two.dns = ["10.64.0.1", "10.64.0.2"]
        #expect(has(plan(DNSChoice(overrides: true, server: .typed(TypedDNS(kind: .plain, addresses: ["10.64.0.2"]))), two), "10.64.0.2"))
    }

    /// To try the VPN, a server is needed that answers plain questions and is only inside.
    @Test func someoneInsideCanAlwaysBeAsked() {
        let choices = [
            DNSChoice(), DNSChoice(custom: ["192.168.1.2"]), DNSChoice(overrides: true, server: .known(.google)),
            DNSChoice(ads: true, overrides: true, server: .nextDNS(NextDNS.Resolver(profile: "abc123")!)),
        ]
        for dns in choices {
            #expect(plan(dns).inside == "10.64.0.1" && has(plan(dns), "10.64.0.1"), "\(dns)")
        }
        #expect(plan(DNSChoice(ads: true)).inside == "100.64.0.1" && !has(plan(DNSChoice(ads: true)), "10.64.0.1"))
        var none = identity
        none.dns = []
        #expect(plan(DNSChoice(overrides: true, server: .known(.google)), none).inside == "10.64.0.1")
        none.dns = ["fc00:bbbb::1"]
        #expect(plan(DNSChoice(), none).inside == nil)
        var settings = TunnelSettings()
        settings.mode = .loopbackOnly
        settings.dns = choices[2]
        let alone = NetworkPlan(settings: settings, identity: identity)
        #expect(alone.inside == nil && alone.dns.isEmpty && alone.dnsKind == .plain && alone.included == [IPRange("10.7.0.1/32")!] && alone.lookups == nil)
    }

    /// Without a VPN Loopway asks by itself, so iOS only hears of one address, whatever was chosen.
    @Test func dnsAlone() {
        var settings = TunnelSettings()
        settings.mode = .dnsOnly
        let ours = [IPRange("10.7.0.53/32")!]
        func made(_ dns: DNSChoice, _ identity: Identity? = nil) -> NetworkPlan {
            settings.dns = dns
            return NetworkPlan(settings: settings, identity: identity)
        }
        for identity in [nil, identity] {
            let plan = made(DNSChoice(overrides: true, server: .known(.google)), identity)
            #expect(plan.dns == ["10.7.0.53"] && plan.dnsKind == .plain && plan.inside == "10.7.0.53" && plan.included == ours && plan.excluded.isEmpty)
            #expect(plan.addresses == [IPRange("10.7.0.0/32")!] && plan.carried.isEmpty)
        }
        // Nothing of the internet goes into the tunnel, also with the loopback.
        settings.mode = .dnsAndLoopback
        #expect(made(DNSChoice()).included == ours + [IPRange("10.7.0.1/32")!])
        // The switch for the VPN's DNS, its filters and its fallback don't matter here.
        let nextDNS = DNSServer.nextDNS(NextDNS.Resolver(profile: "abc123")!)
        let quad9 = "kind=https\nplace=https://dns.quad9.net/dns-query\naddress=9.9.9.9\naddress=149.112.112.112\naddress=2620:fe::fe\naddress=2620:fe::9"
        #expect(made(DNSChoice(ads: true)).lookups == quad9)
        #expect(made(DNSChoice(overrides: false, server: nextDNS)).lookups?.hasPrefix("kind=https\nplace=https://dns.nextdns.io/abc123") == true)
        #expect(made(DNSChoice(overrides: false, server: nextDNS, way: .tls)).lookups?.contains("\nplace=") == true)
        #expect(made(DNSChoice(custom: ["192.0.2.1", "2001:db8::1"])).lookups == "kind=plain\naddress=192.0.2.1\naddress=2001:db8::1")
        #expect(made(DNSChoice(server: .typed(TypedDNS(kind: .tls(host: "dns.example"), addresses: ["192.0.2.1"])))).lookups == "kind=tls\nplace=dns.example\naddress=192.0.2.1")
        // Saved without addresses, it would find nothing.
        #expect(made(DNSChoice(server: .typed(TypedDNS(kind: .tls(host: "dns.example"), addresses: [])))).lookups == quad9)
        // It would ask itself forever.
        #expect(!TypedDNS.isUsable("10.7.0.53"))
        // Every change reaches the tunnel.
        #expect(made(DNSChoice(server: nextDNS)) != made(DNSChoice(server: nextDNS, way: .tls)))
    }

    @Test func modes() {
        for mode in Mode.allCases {
            #expect(Mode(mode.way, hasLoopback: mode.hasLoopback) == mode)
            #expect(mode.hasVPN == (mode.way == .vpn))
        }
        #expect(Mode(.loopback, hasLoopback: false) == .loopbackOnly && Mode.allCases.filter(\.hasLoopback) == [.vpnAndLoopback, .dnsAndLoopback, .loopbackOnly])
    }

    /// The adapter compares the plans as texts, and only then tells iOS.
    @Test func everyChangeIsSeen() {
        let a = NextDNS.Resolver(profile: "abc123")!, b = NextDNS.Resolver(profile: "abc124")!
        let choices = [
            DNSChoice(), DNSChoice(overrides: true, server: .nextDNS(a)), DNSChoice(overrides: true, server: .nextDNS(b)),
            DNSChoice(overrides: true, server: .nextDNS(a), way: .tls), DNSChoice(overrides: true, server: .nextDNS(b), way: .tls),
            DNSChoice(overrides: true, server: .typed(TypedDNS(kind: .plain, addresses: KnownDNS.google.addresses))),
            DNSChoice(overrides: true, server: .known(.google)), DNSChoice(overrides: true, server: .known(.google), way: .tls),
        ]
        #expect(Set(choices.map { "\(plan($0))" }).count == choices.count)
        for one in choices { for other in choices { #expect((plan(one) == plan(other)) == (one == other)) } }
    }

    // MARK: Saving

    @Test func choicesAreSaved() throws {
        for server in [
            DNSServer.known(.adguard), .nextDNS(NextDNS.Resolver(profile: "abc123")!), .typed(TypedDNS(kind: .plain, addresses: ["9.9.9.9"])),
            .typed(TypedDNS(kind: .https(URL(string: "https://dns.example/q")!), addresses: ["192.0.2.5"])), .typed(TypedDNS(kind: .tls(host: "dns.example"), addresses: ["192.0.2.5"])),
        ] {
            let dns = DNSChoice(ads: true, overrides: true, server: server, way: .tls)
            #expect(try JSONDecoder().decode(DNSChoice.self, from: JSONEncoder().encode(dns)) == dns)
        }
    }

    /// A service only a later version knows must not take the other settings with it.
    @Test func strangeChoicesDontSpoilTheRest() throws {
        for strange in [#""server":{"known":{"_0":"newone"}},"way":"quic""#, #""server":{"nextDNS":{"_0":{"profile":"../x"}}}"#, #""server":5,"overrides":"yes""#] {
            let json = #"{"mode":"vpnOnly","allowsLocalNetwork":false,"blocksWithoutVPN":true,"dns":{"ads":true,"trackers":false,"malware":false,"custom":[],\#(strange)}}"#
            let settings = try JSONDecoder().decode(TunnelSettings.self, from: Data(json.utf8))
            #expect(settings.mode == .vpnOnly && settings.blocksWithoutVPN && settings.dns.ads && settings.dns.server == nil && settings.dns.way == nil)
            #expect(NetworkPlan(settings: settings, identity: identity).dns == ["100.64.0.1"])
        }
    }
}

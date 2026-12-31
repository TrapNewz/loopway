import Foundation
import Testing

@testable import LoopwayCore

@Suite struct SettingsTests {
    private let identity = Identity(key: SecretKey(base64: Made.key("p"))!, addresses: ["10.99.1.2/32", "fc00:bbbb::2/128"], dns: ["10.64.0.1"])

    @Test func dnsFilters() {
        #expect(DNSChoice().servers(usual: ["10.64.0.1"]) == ["10.64.0.1"])
        #expect(DNSChoice().servers(usual: []) == ["10.64.0.1"])
        #expect(DNSChoice(ads: true).servers(usual: []) == ["100.64.0.1"])
        #expect(DNSChoice(trackers: true).servers(usual: []) == ["100.64.0.2"])
        #expect(DNSChoice(ads: true, trackers: true).servers(usual: []) == ["100.64.0.3"])
        #expect(DNSChoice(malware: true).servers(usual: []) == ["100.64.0.4"])
        #expect(DNSChoice(ads: true, trackers: true, malware: true).servers(usual: []) == ["100.64.0.7"])
        #expect(DNSChoice(ads: true, custom: ["9.9.9.9"]).servers(usual: []) == ["9.9.9.9"])
        #expect(DNSChoice(ads: true, custom: ["nonsense"]).servers(usual: []) == ["100.64.0.1"])
    }

    /// Word for word what 0.1.0 saved, made with its own code. The routes are the ones it chose.
    @Test func settingsOfTheFirstVersion() throws {
        let read = { (dns: String) in
            let text = #"{"allowsLocalNetwork":true,"blocksWithoutVPN":false,"dns":\#(dns),"mode":"vpnAndLoopback"}"#
            return try JSONDecoder().decode(TunnelSettings.self, from: Data(text.utf8))
        }
        let usual = ["0.0.0.0/0", "::/0"].map { IPRange($0)! }
        let loopback = IPRange("10.7.0.1/32")!

        let plain = try read(#"{"ads":false,"custom":[],"malware":false,"trackers":false}"#)
        #expect(plain == TunnelSettings() && !plain.dns.isOverriding && plain.dns.chosen == nil)
        var plan = NetworkPlan(settings: plain, identity: identity)
        #expect(plan.dns == ["10.64.0.1"] && plan.dnsKind == .plain && plan.included == usual + [IPRange("10.64.0.1")!, loopback] && plan.excluded.count == 9)

        let filters = try read(#"{"ads":true,"custom":[],"malware":true,"trackers":false}"#)
        plan = NetworkPlan(settings: filters, identity: identity)
        #expect(plan.dns == ["100.64.0.5"] && plan.dnsKind == .plain && plan.included == usual + [IPRange("100.64.0.5")!, loopback])

        // Typed addresses win over the filters, and the one at home stays there. New is only the
        // route to the VPN's own server, which is asked to try the VPN.
        let typed = try read(#"{"ads":true,"custom":["192.168.1.2","9.9.9.9"],"malware":false,"trackers":false}"#)
        #expect(typed.dns.isOverriding && typed.dns.chosen == .typed(TypedDNS(kind: .plain, addresses: ["192.168.1.2", "9.9.9.9"])))
        plan = NetworkPlan(settings: typed, identity: identity)
        #expect(plan.dns == ["192.168.1.2", "9.9.9.9"] && plan.dnsKind == .plain)
        #expect(Set(plan.included) == Set(usual + [IPRange("9.9.9.9")!, IPRange("10.64.0.1")!, loopback]))
    }

    @Test func typedDNS() {
        #expect(DNSChoice.parse("1.1.1.1, 2606:4700:4700::1111") == ["1.1.1.1", "2606:4700:4700::1111"])
        #expect(DNSChoice.parse("") == [])
        for bad in ["1.1.1", "dns.example", "1.1.1.1/32", "1.1.1.1 1.1.1.2 1.1.1.3 1.1.1.4 1.1.1.5"] { #expect(DNSChoice.parse(bad) == nil) }
    }

    @Test func theLineToTheExtension() throws {
        let line = try #require(Line(port: 20_000, secret: Data(repeating: 7, count: 32)))
        #expect(line.ports == [20_000, 20_001, 20_002, 20_003, 20_004])
        // No ports that others are used to, none past the end, and no short secret.
        #expect(Line(port: 80, secret: Data(repeating: 7, count: 32)) == nil)
        #expect(Line(port: 65_533, secret: Data(repeating: 7, count: 32)) == nil)
        #expect(Line(port: 20_000, secret: Data(repeating: 7, count: 16)) == nil)
        #expect(!"\(line)".contains(line.secret.base64))

        let payload = Payload(identities: [identity], servers: [], settings: TunnelSettings(), choice: .smart, line: line)
        #expect(try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload)).line == line)
        // What an older version kept has none.
        let old = Payload(identities: [identity], servers: [], settings: TunnelSettings(), choice: .smart)
        let text = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        #expect(!text.contains("\"line\""))
        #expect(try JSONDecoder().decode(Payload.self, from: Data(text.utf8)).line == nil)
    }

    /// Written by 0.2.1, as the VPN part still has it after an update. iOS may start it with that before
    /// the app was opened.
    @Test func theCopyFromBeforeAnUpdate() throws {
        let text = #"{"choice":{"city":{"_0":"ca-mtr"}},"facts":{"ca-mtr-wg-001":{"gigabits":10,"isActive":true}},"identity":{"addresses":["10.99.1.2/32"],"dns":["10.64.0.1"],"key":"\#(Made.key("p"))"},"latencies":{"ca-mtr":12},"line":{"port":50000,"secret":"\#(Made.key("l"))"},"position":{"date":800000000,"latitude":45.5,"longitude":-73.6,"zone":"America/Toronto"},"seed":18446744073709551615,"servers":[{"host":"192.0.2.1","id":"ca-mtr-wg-001","port":51820,"publicKey":"\#(Made.key("s"))"}],"settings":{"allowsLocalNetwork":true,"blocksWithoutVPN":true,"dns":{"ads":true,"custom":[],"malware":false,"overrides":true,"server":{"nextDNS":{"_0":{"profile":"abc123"}}},"trackers":false,"way":"tls"},"mode":"vpnOnly"}}"#
        let old = try JSONDecoder().decode(Payload.self, from: Data(text.utf8))
        #expect(old.usable.map(\.city) == ["ca-mtr"] && old.identity(for: old.servers[0])?.key.base64 == Made.key("p") && old.cutsOff && old.choice == .city("ca-mtr") && old.position != nil)
        let plan = NetworkPlan(settings: old.settings, identity: old.identity(for: old.servers[0]))
        #expect(plan.dns == NextDNS.Resolver.addresses.filter { !$0.contains(":") } && plan.dnsKind == .tls(host: "abc123.dns.nextdns.io") && plan.lookups == nil)
        for server in [#"{"known":{"_0":"quad9"}}"#, #"{"typed":{"_0":{"addresses":["192.0.2.53"],"kind":{"plain":{}}}}}"#, #"{"typed":{"_0":{"addresses":["192.0.2.53"],"kind":{"https":{"_0":"https://dns.example/q"}}}}}"#, #"{"typed":{"_0":{"addresses":["192.0.2.53"],"kind":{"tls":{"host":"dns.example"}}}}}"#] {
            let settings = try JSONDecoder().decode(TunnelSettings.self, from: Data(#"{"allowsLocalNetwork":true,"blocksWithoutVPN":false,"dns":{"ads":false,"custom":[],"malware":false,"overrides":true,"server":\#(server),"trackers":false,"way":"tls"},"mode":"vpnAndLoopback"}"#.utf8))
            #expect(settings.mode == .vpnAndLoopback && settings.dns.chosen != nil && settings.dns.isOverriding, "\(server)")
        }
    }

    @Test func whatMattersStaysInTheLog() {
        var log = LogBook(most: 5)
        log.add("Trying us-lax-wg-001")
        for number in 1...10 { log.add(LogBook.wireGuard + "talk \(number)") }
        log.add(LogBook.wireGuard + "broken", isError: true)
        #expect(log.after(0).map(\.text) == ["Trying us-lax-wg-001", "WireGuard: talk 8", "WireGuard: talk 9", "WireGuard: talk 10", "WireGuard: broken"])
        // The app may still count from a log that was longer than this new one.
        #expect(log.after(350).count == 5)
        #expect(log.after(12).isEmpty)
    }

    @Test func routesOfTheVPN() {
        var settings = TunnelSettings()
        let plan = NetworkPlan(settings: settings, identity: identity)
        #expect(plan.addresses.map(\.address) == ["10.99.1.2", "fc00:bbbb::2"])
        #expect(plan.included.contains(IPRange("0.0.0.0/0")!) && plan.included.contains(IPRange("::/0")!))
        // 10.0.0.0/8 stays at home, but these two addresses in it don't.
        #expect(plan.excluded.contains(IPRange("10.0.0.0/8")!))
        #expect(plan.included.contains(IPRange("10.7.0.1/32")!) && plan.included.contains(IPRange("10.64.0.1")!))
        settings.allowsLocalNetwork = false
        #expect(NetworkPlan(settings: settings, identity: identity).excluded.isEmpty)
        settings.mode = .vpnOnly
        #expect(!NetworkPlan(settings: settings, identity: identity).included.contains(IPRange("10.7.0.1/32")!))
    }

    @Test func dnsAtHomeStaysAtHome() {
        var settings = TunnelSettings()
        settings.dns.custom = ["192.168.1.2", "9.9.9.9"]
        let plan = NetworkPlan(settings: settings, identity: identity)
        #expect(plan.dns == ["192.168.1.2", "9.9.9.9"])
        #expect(!plan.included.contains(IPRange("192.168.1.2")!) && plan.included.contains(IPRange("9.9.9.9")!))
        settings.allowsLocalNetwork = false
        #expect(NetworkPlan(settings: settings, identity: identity).included.contains(IPRange("192.168.1.2")!))
    }

    @Test func networks() {
        let cases = [("10.0.0.0/8", "10.255.1.2", true), ("10.0.0.0/8", "11.0.0.1", false), ("172.16.0.0/12", "172.31.9.9", true),
            ("172.16.0.0/12", "172.32.0.0", false), ("0.0.0.0/0", "8.8.8.8", true), ("fc00::/7", "fd12::1", true), ("fe80::/10", "fec0::1", false),
            ("10.7.0.1/32", "10.7.0.1", true), ("10.7.0.1/32", "10.7.0.2", false), ("0.0.0.0/0", "::1", false), ("10.0.0.0/8", "x", false)]
        for (network, address, isIn) in cases { #expect(IPRange(network)!.contains(address) == isIn, "\(address) in \(network)") }
    }

    @Test func loopbackAloneTouchesNothingElse() {
        var settings = TunnelSettings()
        settings.mode = .loopbackOnly
        for plan in [NetworkPlan(settings: settings, identity: nil), NetworkPlan(settings: settings, identity: identity)] {
            #expect(plan.included == [IPRange("10.7.0.1/32")!] && plan.excluded.isEmpty && plan.dns.isEmpty)
            #expect(plan.addresses == [IPRange("10.7.0.0/32")!])
        }
    }

    @Test func connectsByItself() {
        var auto = AutoConnect()
        #expect(auto.rules.isEmpty)
        auto.onWiFi = true
        #expect(auto.rules == [.connect(.wiFi), .leaveAloneOn(.mobileData)])
        auto.except = ["Home", " ", ""]
        auto.onMobileData = true
        #expect(auto.rules == [.leaveAlone(["Home"]), .connect(.wiFi), .connect(.mobileData)])
        auto.onWiFi = false
        #expect(auto.rules == [.leaveAloneOn(.wiFi), .connect(.mobileData)])
    }

    @Test func masks() {
        #expect(IPRange("10.0.0.0/8")!.mask == "255.0.0.0" && IPRange("0.0.0.0/0")!.mask == "0.0.0.0")
        #expect(IPRange("1.2.3.4")!.mask == "255.255.255.255" && IPRange("172.16.0.0/12")!.mask == "255.240.0.0")
        for bad in ["", "/", "1.2.3.4/", "1.2.3.4/-1", "1.2.3.4/+8", "1.2.3.4/8/8", "::/129"] { #expect(IPRange(bad) == nil) }
    }
}

@Suite struct SecrecyTests {
    @Test func keysCannotBePrinted() throws {
        let key = SecretKey(base64: Made.key("p"))!
        let payload = Payload(
            identities: [Identity(key: key, addresses: ["10.99.1.2/32"], dns: [])], servers: [], settings: TunnelSettings(), choice: .smart)
        var dumped = ""
        dump(payload, to: &dumped)
        for text in ["\(key)", String(reflecting: key), "\(payload)", String(reflecting: payload), dumped, "\(Request.apply(payload))"] {
            #expect(!text.contains(Made.key("p")))
        }
        let back = try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload))
        #expect(back == payload)
        // Also not in the error when one is wrong.
        do {
            _ = try JSONDecoder().decode(SecretKey.self, from: Data("\"c2VjcmV0\"".utf8))
            Issue.record("a short key was taken")
        } catch { #expect(!"\(error)".contains("c2VjcmV0")) }
    }

    @Test func theLogIsClean() {
        #expect(LogBook.clean("key \(Made.key("p")) end") == "key [hidden] end")
        #expect(LogBook.clean("private_key=\(String(repeating: "a1", count: 32))") == "private_key=[hidden]")
        #expect(LogBook.clean("account 1234 5678 9012 3456 and 1234567890123456") == "account [hidden] and [hidden]")
        #expect(LogBook.clean("from 10.99.1.2 to 10.7.0.1") == "from [address] to 10.7.0.1")
        #expect(LogBook.clean("peer(abcd…wxyz) - Received handshake response") == "peer(abcd…wxyz) - Received handshake response")
    }

    @Test func theLogStaysShort() {
        var book = LogBook(most: 3)
        for number in 1...5 { book.add("line \(number)") }
        #expect(book.after(0).map(\.text) == ["line 3", "line 4", "line 5"] && book.after(4).map(\.id) == [5])
    }
}

@Suite struct OutsideTests {
    @Test func theServerList() {
        let json = """
            [{"hostname":"us-lax-wg-002","active":true,"network_port_speed":20,"new":{"a":1}},
             {"hostname":"us-lax-wg-003","active":false,"network_port_speed":10},{"hostname":5},"what",
             {"hostname":"us-lax-wg-004"}]
            """
        let facts = ServerList.read(Data(json.utf8))
        #expect(facts?.count == 3 && facts?["us-lax-wg-002"] == ServerFacts(isActive: true, gigabits: 20))
        #expect(facts?["us-lax-wg-003"]?.isActive == false && facts?["us-lax-wg-004"] == ServerFacts(isActive: true, gigabits: 0))
        for bad in ["", "[]", "{}", "<html>", "[1,2]"] { #expect(ServerList.read(Data(bad.utf8)) == nil) }
    }

    @Test func pings() {
        let ping = Echo.request(identifier: 0xABCD, sequence: 7)
        #expect(ping[0] == 8 && Echo.checksum(ping) == 0)
        #expect(Echo.answer(ping, identifier: 0xABCD) == nil, "our own question is no answer")
        var pong = ping
        pong[0] = 0
        #expect(Echo.answer(pong, identifier: 0xABCD) == 7 && Echo.answer(pong, identifier: 1) == nil)
        // IPv6 has other numbers, and the system does the sum.
        var other = Echo.request(identifier: 0xABCD, sequence: 7, isIPv6: true)
        #expect(other[0] == 128 && other[2] == 0 && other[3] == 0 && Echo.answer(other, identifier: 0xABCD, isIPv6: true) == nil)
        other[0] = 129
        #expect(Echo.answer(other, identifier: 0xABCD, isIPv6: true) == 7 && Echo.answer(pong, identifier: 0xABCD, isIPv6: true) == nil)
        let header: [UInt8] = [0x45] + [UInt8](repeating: 0, count: 19)
        #expect(Echo.answer(header + pong, identifier: 0xABCD) == 7)
        #expect(Echo.answer(header, identifier: 0) == nil && Echo.answer([], identifier: 0) == nil && Echo.answer([0x4F], identifier: 0) == nil)
        #expect(Echo.typical([30, 10, 12]) == 12 && Echo.typical([10, 90]) == 10 && Echo.typical([]) == nil)
    }

    private func profile(_ entitlements: String) -> Data {
        Data([0x30, 0x82, 0xFF, 0x00]) + Data("""
            <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>
            <key>application-identifier</key><string>TEAM.com.example</string>\(entitlements)</dict></dict></plist>
            """.utf8) + Data([0xA0, 0x82, 0x00, 0xFF])
    }

    @Test func signatures() {
        let key = "<key>com.apple.developer.networking.networkextension</key>"
        #expect(Signature.vpn(profile: profile(key + "<array><string>app-proxy-provider</string><string>packet-tunnel-provider</string></array>")) == .allowed)
        #expect(Signature.vpn(profile: profile(key + "<array><string>app-proxy-provider</string></array>")) == .missing)
        #expect(Signature.vpn(profile: profile("")) == .missing)
        #expect(Signature.vpn(profile: nil) == .unknown && Signature.vpn(profile: Data("junk".utf8)) == .unknown)
        #expect(Signature.vpn(profile: Data("</plist><?xml".utf8)) == .unknown)
    }

    @Test func profilesForBundleIDs() {
        let only = profile("")
        #expect(Signature.covers("com.example", profile: only) == true)
        #expect(Signature.covers("com.example.tunnel", profile: only) == false)
        let wild = Data(String(decoding: only, as: UTF8.self).replacingOccurrences(of: "TEAM.com.example", with: "TEAM.com.example.*").utf8)
        #expect(Signature.covers("com.example.tunnel", profile: wild) == true && Signature.covers("com.other", profile: wild) == false)
        let all = Data(String(decoding: only, as: UTF8.self).replacingOccurrences(of: "TEAM.com.example", with: "TEAM.*").utf8)
        #expect(Signature.covers("com.other.tunnel", profile: all) == true)
        #expect(Signature.covers("com.example", profile: nil) == nil)
    }
}

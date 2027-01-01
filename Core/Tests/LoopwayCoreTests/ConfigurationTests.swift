import Foundation
import Testing

@testable import LoopwayCore

@Suite struct YAMLTests {
    private func read(_ text: String) throws -> YAML { try YAML.read(text) }

    /// Lists and maps as one line, to compare them.
    private func flat(_ value: YAML?) -> String {
        switch value {
        case nil: "?"
        case .nothing: "~"
        case .text(let text): "'\(text)'"
        case .list(let all): "[" + all.map { flat($0) }.joined(separator: " ") + "]"
        case .map(let all): "{" + all.sorted { $0.key < $1.key }.map { "\($0.key)=\(flat($0.value))" }.joined(separator: " ") + "}"
        }
    }

    @Test(arguments: [
        ("a: 1\nb:\n  c: x y\n  d:\n    - 1\n    - 2\n", "{a='1' b={c='x y' d=['1' '2']}}"),
        // The dashes may stand right below the key, and a map right behind a dash.
        ("a:\n- b: 1\n  c: 2\n-\n  b: 3\n- - 4\n  - 5\nz: 6", "{a=[{b='1' c='2'} {b='3'} ['4' '5']] z='6'}"),
        ("{\"a\": [1, 'x, y', {b: 2,},], \"c\":null}", "{a=['1' 'x, y' {b='2'}] c=~}"),
        ("a: [1,\n  2, # two\n  3]\nb: {x: 1,\n\ny: 2}", "{a=['1' '2' '3'] b={x='1' y='2'}}"),
        ("# before\n%YAML 1.2\n---\na: 1 # one\n\n# between\nb: x#y\n...\nc: 3", "{a='1' b='x#y'}"),
        ("a: ~\nb: null\nc:\nd: 'null'\ne: ''", "{a=~ b=~ c=~ d='null' e=''}"),
        ("ip6: fd00::1\nurl: https://a.example/q#b&c=d\nn: 007\n'k 1': v\n\"k\\t2\" : w\n+.lan: x", "{+.lan='x' ip6='fd00::1' k\t2='w' k 1='v' n='007' url='https://a.example/q#b&c=d'}"),
        ("a: 'it''s'\nb: \"\\u00e9 \\x41 \\U0001F1E8 \\uD83C\\uDDE6 \\\\ \\/\"", "{a='it's' b='\u{e9} A \u{1F1E8} \u{1F1E6} \\ /'}"),
        ("a: one\n  two\n\n  three\nb: \"one\n  two\\\n  !\"", "{a='one two\nthree' b='one two!'}"),
        ("a: |\n  x\n   y\n\n  z\nb: >-\n  x\n  y\n\n  z\nc: |+\n  x\n\nd: 1", "{a='x\n y\n\nz\n' b='x y\nz' c='x\n\n' d='1'}"),
        ("a: !!str 1\nb: !<x> [2]", "{a='1' b=['2']}"),
        ("", "~"), ("# nothing", "~"), ("---", "~"), ("just text", "'just text'"),
    ])
    func allWaysToWrite(_ text: String, _ expected: String) throws {
        #expect(flat(try read(text)) == expected)
        #expect(flat(try read("\u{FEFF}" + text.replacing("\n", with: "\r\n"))) == expected, "from Windows")
        #expect(flat(try read(text.replacing("\n", with: "\r"))) == expected)
    }

    @Test func anchors() throws {
        let text = """
            usual: &usual {type: wireguard, port: 1, udp: true}
            other: &other
              port: 2
              mtu: 1300
            all:
              - &first
                <<: *usual
                name: a
              - {name: b, <<: *usual, port: 3}
              - name: c
                <<: [*other, *usual]
              - *first
            """
        let all = try read(text)["all"]
        #expect(flat(all) == "[{name='a' port='1' type='wireguard' udp='true'} {name='b' port='3' type='wireguard' udp='true'} {mtu='1300' name='c' port='2' type='wireguard' udp='true'} {name='a' port='1' type='wireguard' udp='true'}]")
        // People forget the quotes. Nobody has that name, so it is text.
        #expect(flat(try read("a:\n  - *.lan\n  - '*.lan'")) == "{a=['*.lan' '*.lan']}")
    }

    @Test(arguments: [
        // One, three and seven spaces, comments that aren't indented, and tabs in all places.
        "a:\n - b: 1\n   c:\n          d: 2\n", "a:\n   - b: 1\n# here\n     c:\n      d: 2", "a:\n\t- b: 1\n\t  c:\n\t\t\td: 2", "a:\t\n- b:\t1\t\n  c:   \t\n    d: 2 \t# x\n\t\n",
    ])
    func oddIndentation(_ text: String) throws { #expect(flat(try read(text)) == "{a=[{b='1' c={d='2'}}]}") }

    @Test(arguments: [
        "a: [1, 2", "a: {b: 1", "a: \"x", "a: 'x", "a: [1}", "a: 1\n b: 2", "a:\n  - 1\n - 2", "a:\n    b: 1\n  c: 2", "a: \"x\" y", "a: \"\\x4\"", "a: \"\\", "a: [1] 2", "- a\nb: 1", "a: 1\n- b",
        "a: |x\n  b", "a: {[1]: 2}",
    ])
    func whatIsBroken(_ text: String) { #expect(throws: YAML.Broken.self) { try read(text) } }

    /// The files are from anywhere. On the phone they are read by a thread with 512 KB of stack.
    @Test func nobodyCanHurtIt() async throws {
        let deep = 100_000
        let hostile = [
            String(repeating: "[", count: deep), String(repeating: "{a: ", count: deep), String(repeating: "- ", count: deep),
            (0..<3000).map { String(repeating: " ", count: $0) + "a:\n" }.joined(),
            // Copies of copies of copies.
            "a: &a {" + (0..<1000).map { "k\($0): 1" }.joined(separator: ",") + "}\nb:\n" + String(repeating: "- {<<: *a, x: 1}\n", count: 5000),
        ]
        let broken = await withCheckedContinuation { done in
            let thread = Thread { done.resume(returning: hostile.count { (try? YAML.read($0)) == nil }) }
            thread.stackSize = 512 << 10
            thread.start()
        }
        #expect(broken == hostile.count)
        // Nine to the power of twenty, but only as many as there are signs. Reading it costs nothing.
        var bomb = "x0: &x0 [a, a, a, a, a, a, a, a, a]\n"
        for level in 1...20 { bomb += "x\(level): &x\(level) [" + Array(repeating: "*x\(level - 1)", count: 9).joined(separator: ", ") + "]\n" }
        #expect(try read(bomb)["x20"]?.list.count == 9)
        #expect(flat(try read("a: &a [*a]")) == "{a=['*a']}", "nothing can hold itself")
    }

    @Test func survivesNonsense() {
        let good = [UInt8](Data(ConfigurationTests.profile.utf8))
        for end in stride(from: 0, to: good.count, by: 3) { _ = try? YAML.read(String(decoding: good[..<end], as: UTF8.self)) }
        var dice = Dice(state: 5)
        let signs = [UInt8](" \n\t:-,[]{}'\"#&*|>\\a!?%".utf8)
        for _ in 0..<3000 {
            var bad = good
            for _ in 0..<4 { bad[Int.random(in: 0..<bad.count, using: &dice)] = signs.randomElement(using: &dice)! }
            let text = String(decoding: bad, as: UTF8.self)
            _ = try? YAML.read(text)
            _ = try? ConfigurationReader.read(text)
        }
    }
}

@Suite final class ConfigurationTests {
    /// Everything that is in a usual one.
    static let profile = """
        # made up
        mixed-port: 7890
        mode: rule
        dns:
          enable: true
          enhanced-mode: fake-ip
          fake-ip-filter: ['*.lan', "+.local"]
          nameserver:
            - https://dns.example/dns-query
        proxies:
          - name: "🇨🇦 Montréal 01"
            type: wireguard
            server: 192.0.2.1
            port: 51820
            ip: 10.99.1.2
            ipv6: fd00:99::2/128
            private-key: \(Made.key("p"))
            public-key: \(Made.key("s"))
            pre-shared-key: \(Made.key("t"))
            dns: [10.99.0.1]
            allowed-ips: ['0.0.0.0/0']
            mtu: 1420
            udp: true
            reserved: [0, 0, 0]
          - {name: us-lax-wg-002, type: wireguard, server: us.example, port: "443", ip: 10.99.1.2/32, private-key: \(Made.key("p")), public-key: \(Made.key("u")), udp: true}
          - {name: Tokyo, type: vmess, server: 192.0.2.3, port: 443, uuid: x}
          - {name: Osaka, type: vmess, server: 192.0.2.4, port: 443, uuid: x}
          - {name: Paris, type: ss, server: 192.0.2.5, port: 443, cipher: x, password: "!x"}
          - {name: direct, type: direct}
        proxy-groups:
          - name: Auto
            type: url-test
            proxies: ["🇨🇦 Montréal 01", us-lax-wg-002]
          - {name: Pick, type: select, use: [more]}
        proxy-providers:
          more: {type: http, url: "https://sub.example/x", interval: 3600}
        rule-providers:
          ads: {type: http, behavior: domain, url: "https://rules.example/ads.yaml"}
        rules:
          - DOMAIN-SUFFIX,example.com,Auto
          - AND,((DOMAIN,example.org),(NETWORK,UDP)),DIRECT
          - GEOIP,LAN,DIRECT,no-resolve
          - MATCH,Auto
        """

    private func file(_ text: String, name: String = "servers.yaml") -> (name: String, data: Data) { (name, Data(text.utf8)) }

    /// One server, with lines changed or added.
    private func one(_ changes: [String: String] = [:], more: String = "") throws -> (Server, Identity)? {
        var lines = [
            "name": "Home", "type": "wireguard", "server": "192.0.2.1", "port": "51820", "ip": "10.99.1.2", "private-key": Made.key("p"), "public-key": Made.key("s"),
        ]
        lines.merge(changes) { $1 }
        let text = "proxies:\n  - " + lines.filter { !$0.value.isEmpty }.map { "\($0.key): \($0.value)" }.sorted().joined(separator: "\n    ") + "\n" + more
        let result = try ConfigurationReader.read(text)
        lastLeft = result.left
        return result.servers.first.map { ($0.server, $0.identity) }
    }
    private var lastLeft: [Import.Left] = []

    @Test func aUsualProfile() throws {
        let result = try Import.read([file(Self.profile)])
        #expect(result.servers.count == 2 && result.identities.count == 2)
        let montreal = try #require(result.servers.first { $0.name == "🇨🇦 Montréal 01" })
        #expect(montreal.publicKey == Made.key("s") && montreal.host == "192.0.2.1" && montreal.port == 51820 && montreal.file == "servers.yaml" && montreal.place != nil)
        let identity = try #require(result.identity(of: montreal))
        #expect(identity.key.base64 == Made.key("p") && identity.presharedKey?.base64 == Made.key("t") && identity.addresses == ["10.99.1.2/32", "fd00:99::2/128"])
        #expect(identity.dns == ["10.99.0.1"] && identity.mtu == nil && identity.allowed == nil)
        let angeles = try #require(result.servers.first { $0.id == "us-lax-wg-002" })
        #expect(angeles.city == "us-lax" && angeles.number == "002" && angeles.host == "us.example" && angeles.port == 443)
        #expect(result.left == [
            .init(.servers("vmess"), count: 2, name: "Tokyo"), .init(.servers("ss"), name: "Paris"), .init(.rules, count: 2), .init(.groups, count: 2),
            .init(.downloads, count: 2), .init(.dns),
        ])
    }

    /// A made-up file like the ones people write by hand for sideloading.
    @Test func theLoopbackOfAFile() throws {
        let start = """
            mode: rule
            proxies:
              - {name: CA Montreal, type: wireguard, server: 192.0.2.1, port: 51820, ip: 10.99.1.2/32, ipv6: "fd00:99::2/128", private-key: \(Made.key("p")), public-key: \(Made.key("s")), allowed-ips: ['0.0.0.0/0', '::/0'], udp: true, mtu: 1280, remote-dns-resolve: true, dns: [10.64.0.1]}
              - {name: US Los Angeles, type: wireguard, server: 192.0.2.2, port: 51820, ip: 10.99.1.2/32, ipv6: "fd00:99::2/128", private-key: \(Made.key("p")), public-key: \(Made.key("t")), allowed-ips: ['0.0.0.0/0', '::/0'], udp: true, dns: [10.64.0.1]}
            proxy-groups:
              - {name: Pick, type: select, proxies: [All, Canada, USA]}
              - {name: All, type: url-test, proxies: [CA Montreal, US Los Angeles], interval: 600, tolerance: 50}
              - {name: Canada, type: url-test, proxies: [CA Montreal], interval: 600}
              - {name: USA, type: url-test, proxies: [US Los Angeles], interval: 600}
            rules:
              - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve
              - IP-CIDR,172.16.0.0/12,DIRECT
              - IP-CIDR,192.168.0.0/16,DIRECT
              - IP-CIDR6,fe80::/10,DIRECT
              - MATCH,Pick

            """
        func read(_ tun: String) throws -> Import { try Import.read([file(start + tun)]) }
        let all = try read("tun:\n  enable: true\n  stack: gvisor\n  auto-route: true\n  dns-hijack: [any:53]\n  loopback-address:\n    - 10.7.0.1\n")
        #expect(all.asksForLoopback && all.servers.map(\.city).sorted() == ["ca-mtr", "us-lax"] && all.identities.count == 1)
        #expect(all.left == [.init(.groups, count: 4)], "home is reached directly here too")
        #expect(try read("tun:\n  enable: true\n  loopback-address: 10.7.0.1/32\n").asksForLoopback)
        // Several, or others: only ours works, and the rest is told.
        let several = try read("tun:\n  enable: true\n  loopback-address: [10.7.0.1, 198.51.100.1, 'fd00::1', 10.7.0.1]\n")
        #expect(several.asksForLoopback && several.left.contains(.init(.loopbacks, count: 2)))
        let other = try read("tun:\n  loopback-address: [198.51.100.1]\n")
        #expect(!other.asksForLoopback && other.left.contains(.init(.loopbacks)))
        #expect(try !read("tun:\n  enable: false\n  loopback-address: [10.7.0.1]\n").asksForLoopback)
        // As text, twice the same, or something that is no address at all.
        for (text, isOurs, others) in [("'10.7.0.1, 198.51.100.9'", true, 1), ("[10.7.0.1/32, 'fd00::1', 'fd00::1/128']", true, 1), ("[null, 10.7.0.1]", true, 0), ("10.7.0.0/24", false, 1), ("", false, 0), ("~", false, 0), ("{a: 10.7.0.1}", false, 0)] {
            let found = try read("tun:\n  loopback-address: \(text)\n")
            #expect(found.asksForLoopback == isOurs && found.left.first { $0.kind == .loopbacks }?.count ?? 0 == others, "\(text)")
        }
        #expect(try !read("").asksForLoopback)
        // Together with what is there, only the new file counts.
        #expect(try !read("").added(to: all).asksForLoopback)
        // Other ways home are rules like any other.
        #expect(try read("sub-rules:\n  a:\n    - IP-CIDR,8.8.8.0/24,DIRECT\n").left.contains(.init(.rules)))
    }

    @Test func oldAndOtherSpellings() throws {
        for key in ["pre-shared-key", "preshared-key", "pre_shared_key"] { #expect(try one([key: Made.key("t")])?.1.presharedKey?.base64 == Made.key("t"), "\(key)") }
        #expect(try one(["pre-shared-key": Data(count: 32).base64EncodedString()])?.1.presharedKey == nil, "only zeros mean none")
        #expect(try one(["ip": "10.99.1.2/24", "ipv6": "FD00::2"])?.1.addresses == ["10.99.1.2/24", "FD00::2/128"])
        #expect(try one(["server": "'[2001:db8::1]'"])?.0.host == "2001:db8::1")
        #expect(try one(["type": "WireGuard"]) != nil)
        #expect(try ConfigurationReader.read("Proxy:\n- {name: a, type: ss}\nRule:\n- DOMAIN,a.example,DIRECT").left == [.init(.servers("ss"), name: "a"), .init(.rules)])
    }

    @Test func numbersThatMatter() throws {
        // What everybody writes says nothing. A small one does.
        #expect(try one(["mtu": "1408"])?.1.mtu == nil && one(["mtu": "1200"])?.1.mtu == 1200 && one(["mtu": "9"])?.1.mtu == nil)
        #expect(try one(["allowed-ips": "['10.0.0.0/8', 'fd00::/8']"])?.1.allowed == ["10.0.0.0/8", "fd00::/8"])
        #expect(try one(["allowed-ips": "[0.0.0.0/1, 128.0.0.0/1]"])?.1.allowed == nil)
        #expect(try one(["allowed-ips": "0.0.0.0/0, ::/0"])?.1.allowed == nil)
    }

    @Test func peers() throws {
        let peer = "{server: 192.0.2.9, port: 9, public-key: \(Made.key("w")), pre-shared-key: \(Made.key("t")), allowed-ips: ['0.0.0.0/0']}"
        // Then what stands beside them doesn't count, not even a wrong one.
        let (server, identity) = try #require(try one(["peers": "[\(peer)]", "ipv6": "fd00::2", "port": "0", "reserved": "[1, 2, 3]"]))
        #expect(server.host == "192.0.2.9" && server.port == 9 && server.publicKey == Made.key("w") && identity.presharedKey?.base64 == Made.key("t"))
        #expect(identity.addresses == ["10.99.1.2/32"], "this server only takes IPv4")
        #expect(try one(["peers": "[\(peer), \(peer)]"]) == nil && lastLeft == [.init(.special, name: "Home")])
    }

    @Test(arguments: [
        ("reserved", "[209, 98, 59]"), ("reserved", "U4An"), ("reserved", "'1'"), ("amnezia-wg-option", "{jc: 5, jmin: 500}"), ("dialer-proxy", "other"),
        ("peers", "[{server: 192.0.2.9, port: 9, reserved: [1, 0, 0]}]"),
    ])
    func whatOurWireGuardCannotDo(_ key: String, _ value: String) throws {
        #expect(try one([key: value]) == nil && lastLeft == [.init(.special, name: "Home")])
    }

    @Test(arguments: [("reserved", "[0, 0, 0]"), ("reserved", "AAAA"), ("reserved", "[]"), ("reserved", "''"), ("amnezia-wg-option", "{}"), ("dialer-proxy", "''"), ("peers", "[]")])
    func whatOnlyLooksLikeIt(_ key: String, _ value: String) throws { #expect(try one([key: value]) != nil) }

    @Test(arguments: [
        ("private-key", "", ConfReader.Problem.noKey), ("private-key", "abc", .badKey), ("ip", "", .noAddress), ("ip", "10.99.1.256", .badAddress), ("server", "", .noServer),
        ("public-key", "", .noServer), ("public-key", "abc", .badServer), ("port", "", .badServer), ("port", "70000", .badServer), ("port", "0", .badServer), ("server", "a b", .badServer),
        ("server", "192.0.2.1/24", .badServer), ("server", "localhost", .badServer), ("server", "0.0.0.0", .badServer), ("server", "127.0.0.1", .badServer), ("ip", "0.0.0.0", .badAddress), ("pre-shared-key", "abc", .badKey), ("allowed-ips", "[x]", .badAddress),
    ])
    func oneThatIsIncomplete(_ key: String, _ value: String, _ problem: ConfReader.Problem) throws {
        #expect(try one([key: value]) == nil && lastLeft == [.init(.file(problem), name: "Home")])
    }

    // MARK: DNS

    @Test func theDNSOfTheServerWins() throws {
        #expect(try one(["dns": "[10.99.0.1, 'https://dns.example/dns-query', fd00::53, 10.99.0.1]"], more: "dns: {nameserver: [9.9.9.9]}")?.1.dns == ["10.99.0.1", "fd00::53"])
        #expect(lastLeft == [.init(.dns)])
    }

    @Test(arguments: [
        ("[9.9.9.9, 'udp://192.0.2.53:53', 'tcp://192.0.2.54']", ["9.9.9.9", "192.0.2.53", "192.0.2.54"], false),
        // Encrypted, but of a service that answers plain questions at known addresses.
        ("['https://dns.quad9.net/dns-query#Auto', 'tls://1.1.1.1:853']", ["9.9.9.9", "149.112.112.112", "1.1.1.1", "1.0.0.1"], false),
        ("['https://dns.example/dns-query']", [], true), ("[system, 'dhcp://en0']", [], true), ("[192.168.1.1, 9.9.9.9]", ["9.9.9.9"], true), ("['192.0.2.53:5353']", [], true),
    ])
    func theCommonOneHelpsOut(_ servers: String, _ expected: [String], _ isLeft: Bool) throws {
        #expect(try one(more: "dns: {enable: true, nameserver: \(servers)}")?.1.dns == expected)
        #expect(lastLeft == (isLeft ? [.init(.dns)] : []))
    }

    @Test func dnsThatIsOffDoesntCount() throws {
        #expect(try one(more: "dns: {enable: false, nameserver: [9.9.9.9]}")?.1.dns == [] && lastLeft.isEmpty)
        _ = try one(more: "dns: {nameserver: [9.9.9.9], nameserver-policy: {'+.example': 1.1.1.1}}")
        #expect(lastLeft == [.init(.dns)])
        _ = try one(more: "hosts: {home.example: 192.0.2.7}")
        #expect(lastLeft == [.init(.dns)])
    }

    // MARK: Names

    @Test func everyServerHasItsOwnID() throws {
        let proxy = { (name: String, host: String) in "- {name: '\(name)', type: wireguard, server: \(host), port: 1, ip: 10.99.1.2, private-key: \(Made.key("p")), public-key: \(Made.key("s"))}\n" }
        let text = "proxies:\n" + proxy("US 1", "192.0.2.1") + proxy("US 1", "192.0.2.2") + proxy("US-1", "192.0.2.3") + proxy("US 1", "192.0.2.1") + proxy("🇺🇸", "192.0.2.4")
            + proxy("ca-mtr-wg-301", "192.0.2.5") + proxy("ca-mtr-wg-301 slow", "192.0.2.6")
        let result = try Import.read([file(text)])
        #expect(result.servers.count == 6 && Set(result.servers.map(\.id)).count == 6, "the fourth is the first one again")
        #expect(result.servers.allSatisfy { !$0.id.isEmpty })
        #expect(result.servers.filter { $0.city == "ca-mtr" }.map(\.number).sorted() == ["301", "ca-mtr-wg-301 slow"])
        #expect(try Import.read([file(text)]) == result, "the same every time")
    }

    /// Two providers call a server the same. The second import must not take the first one's servers away.
    @Test func sameNameFromAnotherProvider() throws {
        let made = { (key: Character, server: Character, host: String) in
            "proxies:\n" + (1...2).map { "- {name: 'US \($0)', type: wireguard, server: \(host)\($0), port: 1, ip: 10.99.1.2, private-key: \(Made.key(key)), public-key: \(Made.key(server))}\n" }.joined()
        }
        let first = try Import.read([file(made("p", "s", "192.0.2."), name: "one.yaml")])
        let second = try Import.read([file(made("q", "t", "198.51.100."), name: "two.yaml")])
        let both = second.added(to: first)
        #expect(both.servers.count == 4 && both.identities.count == 2)
        #expect(both.servers.filter { $0.file == "one.yaml" }.map(\.id) == first.servers.map(\.id), "favourites of the first ones still fit")
        // Once more, and nothing is there twice.
        #expect(second.added(to: both).servers.map(\.id) == both.servers.map(\.id) && first.added(to: both).servers.map(\.id) == both.servers.map(\.id))
        // A new key for the second one ends only the old second one.
        let renewed = try Import.read([file(made("r", "t", "198.51.100."), name: "two.yaml")]).added(to: both)
        #expect(renewed.servers.count == 4 && Set(renewed.identities.map(\.key.base64)) == [Made.key("p"), Made.key("r")])
    }

    // MARK: What a file is

    private static let openVPN = "client\ndev tun\nproto udp\nremote 192.0.2.1 1194\n<ca>\nx\n</ca>\n"

    @Test func theContentCountsAndNotTheName() throws {
        for name in ["servers.conf", "servers.txt", "servers", "servers.zip"] { #expect(try Import.read([file(Self.profile, name: name)]).servers.count == 2, "\(name)") }
        #expect(try Import.read([file(Made.conf(), name: "ca-mtr-wg-301.yaml")]).servers.map(\.id) == ["ca-mtr-wg-301"])
        #expect(FileKind.of(Self.profile) == .configuration && FileKind.of("{\"port\":1,\"proxies\":[]}") == .configuration && FileKind.of("{\n  \"proxies\": [") == .configuration)
        #expect(FileKind.of(Self.openVPN) == .openVPN && FileKind.of("# x\n; y\n [INTERFACE]\n") == .wireGuard)
        for text in ["", "hello", "client", "remote work", "title: x\nrules are rules", "PrivateKey = x"] { #expect(FileKind.of(text) == .unknown, "\(text)") }
        // Saved by Windows as UTF-16.
        let wide = Data([0xFF, 0xFE]) + Self.profile.data(using: .utf16LittleEndian)!
        #expect(try Import.read([("servers.yaml", wide)]).servers.count == 2)
        // A remark in the way old programs write accents.
        #expect(try Import.read([("ca-mtr-wg-301.conf", Data([0x23, 0x4D, 0xE9, 0x0A]) + Data(Made.conf().utf8))]).servers.count == 1)
    }

    @Test func insideAZip() throws {
        let zip = Made.zip([("a/servers.yaml", Data(Self.profile.utf8)), ("ca-mtr-wg-301.conf", Data(Made.conf().utf8)), ("readme.txt", Data("rules: be nice".utf8))])
        let result = try Import.read([("all.zip", zip)])
        #expect(result.servers.count == 3 && Set(result.servers.map(\.file)) == ["all.zip"])
        // Larger than a WireGuard file may be.
        let large = Self.profile + "\n" + String(repeating: "  - DOMAIN,example.com,DIRECT\n", count: 5000)
        #expect(try Import.read([("all.zip", Made.zip([("servers.yml", Data(large.utf8))]))]).left.contains(.init(.rules, count: 5002)))
        #expect(try Import.read([("all.zip", Made.zip([("ca-mtr-wg-301.conf.txt", Data(Made.conf().utf8))]))]).servers.count == 1)
        #expect(throws: Import.Problem.notYet(.openVPN)) { try Import.read([("all.zip", Made.zip([("a.ovpn", Data(Self.openVPN.utf8))]))]) }
    }

    @Test func aMixTakesWhatWorks() throws {
        let files = [
            file(Self.profile), file(Made.conf(), name: "ca-mtr-wg-301.conf"), file(Self.openVPN, name: "a.ovpn"), file(Self.openVPN, name: "b.txt"), file("PK broken", name: "bad.zip"),
            file("proxies: [", name: "bad.yaml"), ("photo.jpg", Data([0xFF, 0xD8, 0x00, 0x80])),
        ]
        let result = try Import.read(files)
        #expect(result.servers.count == 3)
        #expect(result.left.contains(.init(.servers("openvpn"), count: 2, name: "a.ovpn")))
        #expect(result.left.compactMap { left in if case .file = left.kind { left.name } else { nil } } == ["bad.zip", "bad.yaml", "photo.jpg"])
    }

    @Test func nothingToUse() {
        #expect(throws: Import.Problem.notYet(.openVPN)) { try Import.read([file(Self.openVPN, name: "home.conf")]) }
        #expect(throws: Import.Problem.nothingUsable([.init(.servers("ss"), name: "a"), .init(.downloads)])) {
            try Import.read([file("proxies: [{name: a, type: ss}]\nproxy-providers: {x: {type: http, url: 'https://sub.example/x'}}")])
        }
        #expect(throws: Import.Problem.nothingUsable([])) { try Import.read([file("proxies: []")]) }
        #expect(throws: Import.Problem.nothingUsable([.init(.rules, count: 2)])) { try Import.read([file("payload:\n  - DOMAIN,a.example\n  - DOMAIN,b.example")]) }
        #expect(throws: Import.Problem.unreadable("a.yaml", .notText)) { try Import.read([file("proxies: [", name: "a.yaml")]) }
        #expect(throws: Import.Problem.unreadable("a.yml", .notText)) { try Import.read([file("hello", name: "a.yml")]) }
        #expect(throws: Import.Problem.tooLarge) { try Import.read([file("proxies: []\n" + String(repeating: "#\n", count: ConfigurationReader.mostBytes))]) }
    }

    /// What a subscription is made of. Nothing is loaded, but it is known what it was.
    @Test func linksAndSubscriptions() {
        let links = "vless://x@192.0.2.1:443#A\nvless://x@192.0.2.2:443#B\r\nss://eA@192.0.2.3:1#C\n"
        let expected = Import.Problem.nothingUsable([.init(.servers("vless"), count: 2), .init(.servers("ss"))])
        #expect(throws: expected) { try Import.read([file(links, name: "sub.txt")]) }
        let packed = Data(links.utf8).base64EncodedString()
        for text in [packed, packed.replacing("=", with: ""), String(packed.prefix(40)) + "\n" + packed.dropFirst(40)] { #expect(throws: expected) { try Import.read([file(text, name: "sub")]) } }
        for text in ["https://sub.example/x?token=1", " clash://install-config?url=x\n"] { #expect(throws: Import.Problem.nothingUsable([.init(.downloads)])) { try Import.read([file(text, name: "sub.txt")]) } }
        #expect(throws: Import.Problem.nothingUsable([.init(.special)])) { try Import.read([file("wireguard://x@192.0.2.1:1", name: "sub.txt")]) }
    }

    @Test func aProviderCanBringItsServersWithIt() throws {
        let text = "proxy-providers:\n  mine:\n    type: inline\n    payload:\n    - {name: a, type: wireguard, server: 192.0.2.1, port: 1, ip: 10.99.1.2, private-key: \(Made.key("p")), public-key: \(Made.key("s"))}\n"
        let result = try Import.read([file(text)])
        #expect(result.servers.count == 1 && result.left.isEmpty)
    }

    @Test func aLargeOneIsQuick() throws {
        let servers = (0..<1000).map { "  - {name: 'US \($0) | 🇺🇸', type: wireguard, server: 192.0.2.\($0 % 250 + 1), port: \($0 + 1), ip: 10.99.1.2, private-key: \(Made.key("p")), public-key: \(Made.key("s"))}\n" }
        let rules = (0..<40_000).map { "  - DOMAIN-SUFFIX,site\($0).example,DIRECT\n" }
        let text = "proxies:\n" + servers.joined() + "rules:\n" + rules.joined()
        let start = ContinuousClock.now
        let result = try Import.read([file(text)])
        #expect(result.servers.count == 1000 && result.left == [.init(.rules, count: 40_000)])
        // Half a second in a test build on one core. Generous, because other tests run beside it.
        #expect(ContinuousClock.now - start < .seconds(20))
    }

    @Test func tooManyOnPurpose() {
        // One long list, used by a hundred thousand servers.
        let proxy = "&a {type: wireguard, name: x, server: 192.0.2.1, port: 1, ip: 10.0.0.1, private-key: \(Made.key("p")), public-key: \(Made.key("s")), allowed-ips: [" + String(repeating: "10.0.0.0/8,", count: 20_000) + "]}"
        #expect(throws: Import.Problem.tooLarge) { try Import.read([file("proxies:\n- \(proxy)\n" + String(repeating: "- *a\n", count: 100_000))]) }
    }
}

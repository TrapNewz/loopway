import Foundation
import Testing

@testable import LoopwayCore

/// What people do with their files, one thing after the other. Each of these went wrong once.
@Suite struct ImportStoryTests {
    private func conf(_ host: String = "192.0.2.1", key: Character = "p", server: Character = "s", address: String = "10.2.0.2/32", more: String = "", remark: String = "") -> Data {
        Data("""
            [Interface]
            PrivateKey = \(Made.key(key))
            Address = \(address)
            [Peer]
            \(remark)
            PublicKey = \(Made.key(server))
            Endpoint = \(host):51820
            \(more)
            """.utf8)
    }

    private func proxy(_ name: String, host: String = "192.0.2.1", port: Int = 1, address: String = "10.9.0.2", key: Character = "p") -> String {
        "  - {name: '\(name)', type: wireguard, server: \(host), port: \(port), ip: \(address), private-key: \(Made.key(key)), public-key: \(Made.key("s"))}\n"
    }

    private func names(_ left: [Import.Left]) -> [String?] { left.map(\.name) }

    // MARK: Zips

    /// `Canada/1.conf` and `France/1.conf`: only the folder says where they are.
    @Test func theFolderInAZipCounts() throws {
        let zip = Made.zip([("all/Canada/1.conf", conf()), ("all\\France\\wg0.conf", conf("192.0.2.2")), ("Japan/Toronto.conf", conf("192.0.2.3"))])
        let servers = try Import.read([("all.zip", zip)]).servers
        #expect(Set(servers.map { "\($0.host) \($0.city)" }) == ["192.0.2.1 ca-xxx", "192.0.2.2 fr-xxx", "192.0.2.3 ca-tor"])
        #expect(servers.contains { $0.name == "Toronto" })
    }

    /// Other apps call their long profiles `.conf` as well.
    @Test func aLongFileInAZipDoesNotStopTheOthers() throws {
        let long = Data(("proxies:\n  - {name: a, type: ss}\nrules:\n" + String(repeating: "  - DOMAIN,example.com,DIRECT\n", count: 4000)).utf8)
        let result = try Import.read([("all.zip", Made.zip([("a.conf", conf()), ("rules.conf", long)]))])
        #expect(result.servers.count == 1 && result.left == [.init(.servers("ss"), name: "a"), .init(.rules, count: 4000)])
    }

    @Test func whatIsBesideTheFilesInAZipIsToldToo() throws {
        let inner = Made.zip([("x.conf", conf())])
        let zip = Made.zip([
            ("a.conf", conf()), ("b.txt", conf("192.0.2.2")), ("servers.json", Data(#"{"proxies":[{"name":"c","type":"ss"}]}"#.utf8)), ("more.zip", inner),
            ("readme.txt", Data("https://help.example\nDear customer, …".utf8)), ("logo.png", Data([0, 1])), ("LICENSE", Data("Free".utf8)),
        ])
        let result = try Import.read([("all.zip", zip)])
        #expect(result.servers.count == 2 && result.left == [.init(.servers("ss"), name: "c"), .init(.file(.notText), name: "more.zip")])
        #expect(throws: Import.Problem.unreadable("more.zip", .notText)) { try Import.read([("all.zip", Made.zip([("more.zip", inner)]))]) }
    }

    /// "There are no servers in there" would be wrong: nobody could look.
    @Test func aLockedZipIsLockedWhateverItsFilesAreCalled() {
        #expect(throws: Import.Problem.locked) { try Import.read([("all.zip", Made.zip([("wg0.txt", conf())], flags: 1))]) }
        #expect(throws: Import.Problem.nothingFound) { try Import.read([("all.zip", Made.zip([("photo.jpg", conf())], flags: 1))]) }
    }

    /// Windows writes names in a zip with one byte for each letter, as DOS did.
    @Test func accentsFromWindows() throws {
        var zip = Made.zip([("Montr*al.conf", conf()), ("Gen*ve.conf", conf("192.0.2.2"))])
        for (text, byte) in [("Montr*al", 0x82), ("Gen*ve", 0x8A)] as [(String, UInt8)] {
            while let place = zip.range(of: Data(text.utf8)) { zip[place.lowerBound + text.utf8.firstIndex(of: 0x2A)!.utf16Offset(in: text)] = byte }
        }
        #expect(try ZipReader.read(zip) { _ in true }.map(\.name) == ["Montréal.conf", "Genève.conf"])
    }

    // MARK: Keys

    @Test func noKeyEndsUpInANameOrAReport() throws {
        let secret = Made.key("t")
        let files: [(name: String, data: Data)] = [
            ("wg0.conf", conf(remark: "# Name = \(secret)")), ("wg1.conf", conf("192.0.2.2", remark: "# PrivateKey: \(secret.dropLast())")),
            ("a.yaml", Data(("proxies:\n" + proxy(secret, host: "192.0.2.3") + "  - {name: x, type: \(secret)}\n  - {name: \(secret), type: ss}\n  - {name: 'old \(secret)', type: wireguard}\n").utf8)),
        ]
        let result = try Import.read(files)
        #expect(result.servers.count == 3)
        let shown = result.servers.map { "\($0.id) \($0.name ?? "") \($0.city)" }.joined(separator: "\n") + "\(result.left)"
        #expect(!shown.lowercased().contains(secret.prefix(16).lowercased()))
        #expect(result.left.contains(.init(.servers("?"), name: "x")))
    }

    /// The live log is there to be shared, and the ID of a server is on every line of it.
    @Test func theAddressOfAServerIsNotInItsID() throws {
        for host in ["192.0.2.1", "[2001:db8::7]", "home.lan.example"] {
            let one = try Import.read([("wg0.conf", conf(host))]).servers[0]
            #expect(one.name == host.trimmingCharacters(in: ["[", "]"]) && one.id.wholeMatch(of: #/server-[0-9a-f]{8}/#) != nil, "\(one.id)")
        }
        let nameless = try Import.read([("a.yaml", Data(("proxies:\n" + proxy("")).utf8))]).servers[0]
        #expect(nameless.name == "192.0.2.1" && nameless.id.hasPrefix("server-"))
    }

    // MARK: Again and again

    /// A profile for two phones holds each server twice. Choosing it three times changes nothing.
    @Test func theSameFileTwice() throws {
        let text = Data(("proxies:\n" + proxy("A") + proxy("A", address: "10.9.0.3")).utf8)
        let one = try Import.read([("a.yaml", text)])
        let three = try Import.read([("a.yaml", text), ("a (1).yaml", text), ("a (2).yaml", text)])
        #expect(one.servers.count == 2 && three == one)
        #expect(one.added(to: one).servers == one.servers && one.added(to: one).identities.count == 2)
    }

    /// In whatever order they stand, a name with something behind it is another server.
    @Test func twoThatAreAlmostCalledTheSame() throws {
        for names in [["ca-mtr-wg-301 slow", "ca-mtr-wg-301"], ["ca-mtr-wg-301", "ca-mtr-wg-301 slow"]] {
            let text = "proxies:\n" + names.enumerated().map { proxy($1, host: "192.0.2.\($0 + 1)") }.joined()
            let servers = try Import.read([("a.yaml", Data(text.utf8))]).servers
            #expect(servers.map(\.id) == ["ca-mtr-wg-301", "ca-mtr-wg-301-2"] && servers.map(\.number) == ["301", "ca-mtr-wg-301 slow"])
        }
    }

    /// It got a number, because another provider's had the name. Then that one left.
    @Test func aNumberStays() throws {
        let theirs = try Import.read([("ca-mtr-wg-301.conf", conf("192.0.2.9", key: "q", server: "u"))])
        let mine = try Import.read([("a.yaml", Data(("proxies:\n" + proxy("ca-mtr-wg-301 slow")).utf8))])
        let both = mine.added(to: theirs)
        #expect(both.servers.map(\.id) == ["ca-mtr-wg-301", "ca-mtr-wg-301-2"])
        let rest = try #require(both.without(file: "ca-mtr-wg-301.conf"))
        #expect(mine.added(to: rest).servers.map(\.id) == ["ca-mtr-wg-301-2"])
    }

    /// One key, but another shared key for each server: they are different identities, and end together.
    @Test func aNewKeyEndsAllServersOfTheOldOne() throws {
        let made = { (key: Character, id: String, shared: Character) in (name: "\(id).conf", data: conf(key: key, more: "PresharedKey = \(Made.key(shared))")) }
        let old = try Import.read([made("p", "ca-mtr-wg-301", "t"), made("p", "ca-tor-wg-001", "u"), made("r", "us-nyc-wg-001", "v")])
        let all = try Import.read([made("q", "ca-mtr-wg-301", "t")]).added(to: old)
        #expect(all.servers.map(\.id) == ["ca-mtr-wg-301", "us-nyc-wg-001"])
    }

    /// Somebody else may use such a name too. That is no new key, and no reason to throw out 500 servers.
    @Test func aNamesakeIsNoNewKey() throws {
        let many = try Import.read([("all.zip", Made.zip((1...50).map { ("de-fra-wg-\($0).conf", conf("192.0.2.\($0)")) }))])
        let all = try Import.read([("de-fra-wg-1.conf", conf("198.51.100.1", key: "q", server: "u"))]).added(to: many)
        #expect(all.servers.count == 50 && all.identities.count == 2)
    }

    // MARK: Everything left out is told

    @Test func nothingDisappears() throws {
        let entries = "  - {name: x, server: a.example}\n  - ss://abc\n  -\n" + proxy("A")
        #expect(try Import.read([("a.yaml", Data("proxies:\n\(entries)".utf8))]).left == [.init(.servers("?"), count: 2, name: "x")])
        // Two profiles pasted into one file.
        let two = Data(("proxies:\n" + proxy("A") + "rules:\n  - DOMAIN,a.example,A\nproxies:\n" + proxy("B") + "rules:\n  - DOMAIN,b.example,B\n").utf8)
        let result = try Import.read([("a.yaml", two)])
        #expect(result.servers.map(\.name) == ["A", "B"] && result.left == [.init(.rules, count: 2)])
        // Several files, and none of them works: all are told, not only the first.
        let bad = Data("nonsense".utf8)
        #expect(throws: Import.Problem.nothingUsable([.init(.file(.noKey), name: "a.conf"), .init(.file(.noKey), name: "b.conf")])) { try Import.read([("a.conf", bad), ("b.conf", bad)]) }
    }

    @Test func bothReadersAgree() throws {
        // A name that only looks like one of those with a place in it.
        let odd = try Import.read([("a.yaml", Data(("proxies:\n" + proxy("xx-abc-wg-1")).utf8))]).servers[0]
        #expect(odd.country == Server.unknownPlace && odd.name == "xx-abc-wg-1")
        #expect(try Import.read([("a.yaml", Data(("proxies:\n" + proxy("A", host: "my_nas.home.example")).utf8))]).servers[0].host == "my_nas.home.example")
    }

    /// A namesake in America that isn't in the table. The city that is in there would be the wrong one.
    @Test(arguments: ["London, ON", "London CA", "Naples FL", "St Petersburg FL 2", "Paris TX", "Moscow ID", "Melbourne FL", "Vancouver WA"])
    func namesakesInAmerica(_ name: String) { #expect(PlaceReader.place(in: name) == nil) }

    @Test(arguments: [
        ("London OK 1", "gb-lon"), ("Toronto CA", "ca-tor"), ("Vancouver BC", "ca-van"), ("Mumbai IN", "in-bom"), ("Berlin DE", "de-ber"), ("🇺🇸 Naples FL", "us-xfl"), ("🇬🇧 London CA", "gb-lon"),
        ("Frankfurt AZ1", "de-fra"), ("Los Angeles LA", "us-lax"), ("Kansas City KS", "us-mkc"), ("Amsterdam NL", "nl-ams"),
    ])
    func othersStay(_ name: String, _ place: String) { #expect(PlaceReader.place(in: name) == place) }
}

@Suite struct SelectionStoryTests {
    private let toronto = TimeZone(identifier: "America/Toronto")!

    private func server(_ name: String, _ place: String = Server.unknownPlace, _ identity: Int = 0) -> Server {
        Server(id: name, publicKey: Made.key("s"), host: "192.0.2.1", port: 51820, identity: identity, place: place, name: name)
    }

    /// Many servers don't answer pings and work all the same. If those that did answer don't connect,
    /// they are the only hope.
    @Test func whoDidNotAnswerIsTriedLast() {
        let selection = Selection(servers: [server("a"), server("b"), server("c", "ca-mtr")], zone: toronto)
        let queue = selection.queue(for: .smart, latencies: ["zz-a": 20])
        #expect(queue.map(\.server.id) == ["a", "c", "b"])
        #expect(queue[0].reason == .quickest(milliseconds: 20, of: 1) && queue.dropFirst().allSatisfy { $0.reason == .instead(of: "a") })
    }

    /// The subscription of the nearest one is over, but it still answers pings, and always wins.
    /// Going back would cut every connection for some seconds, all day long.
    @Test func aServerThatFailedIsLeftAlone() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var rule = SwitchRule()
        rule.connected(at: start)
        rule.failed("ca-mtr", at: start)
        var tries: [Int] = []
        for minute in 1...(24 * 60) {
            let now = start + Double(minute) * 60
            guard let city = rule.round(current: "ca-tor", latencies: ["ca-mtr": 8, "ca-tor": 40], at: now) else { continue }
            #expect(city == "ca-mtr" && rule.trusts(city, at: now))
            tries.append(minute)
            rule.failed(city, at: now)
        }
        #expect(tries.count <= 5 && tries.first ?? 0 >= 60, "\(tries)")
        // Others are as welcome as ever, and whoever connects anew starts from zero.
        rule.failed("ca-mtr", at: start + 100_000)
        for second in [700.0, 800, 900] { _ = rule.round(current: "ca-tor", latencies: ["ca-mtr": 8, "us-nyc": 12, "ca-tor": 40], at: start + 100_000 + second) }
        #expect(rule.round(current: "ca-tor", latencies: ["ca-mtr": 8, "us-nyc": 12, "ca-tor": 40], at: start + 101_000) == "us-nyc")
        rule.connected(at: start + 101_000)
        #expect(rule.trusts("ca-mtr", at: start + 101_000))
    }

    /// Home and office are in the same city. If the office doesn't answer, home is no replacement.
    @Test func oneNetworkIsNoReplacementForAnother() {
        let identity = { (key: Character, network: String?) in Identity(key: SecretKey(base64: Made.key(key))!, addresses: ["10.2.0.2/32"], dns: [], allowed: network.map { [$0] }) }
        let servers = [server("home", "ca-mtr", 0), server("office", "ca-mtr", 1), server("office 2", "ca-mtr", 1), server("vpn", "ca-mtr", 2)]
        let payload = { (choice: Choice) in
            Payload(identities: [identity("p", "192.168.1.0/24"), identity("q", "10.5.0.0/16"), identity("r", nil)], servers: servers, settings: TunnelSettings(), choice: choice)
        }
        #expect(payload(.server("office")).usable.map(\.id) == ["office", "office 2"] && payload(.server("home")).usable.map(\.id) == ["home"])
        #expect(payload(.server("vpn")).usable.map(\.id) == ["vpn"] && payload(.smart).usable.map(\.id) == ["vpn"] && !payload(.server("home")).takesInternet)
    }
}

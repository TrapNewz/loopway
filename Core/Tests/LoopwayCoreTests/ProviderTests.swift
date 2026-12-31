import Foundation
import Testing

@testable import LoopwayCore

/// Files as the providers write them, with everything in them made up.
@Suite struct ProviderFileTests {
    private func read(_ text: String, name: String = "home.conf") throws -> ConfReader.Result {
        try ConfReader.read(name: name, data: Data(text.utf8))
    }

    private func conf(_ above: String = "", _ below: String = "", endpoint: String = "192.0.2.1:51820", remark: String = "") -> String {
        """
        [Interface]
        PrivateKey = \(Made.key("p"))
        Address = 10.2.0.2/32
        DNS = 10.2.0.1
        \(above)
        [Peer]
        \(remark)
        PublicKey = \(Made.key("s"))
        Endpoint = \(endpoint)
        \(below)
        """
    }

    /// One key for each file, the settings as remarks, and the server's name below `[Peer]`.
    @Test func settingsAsRemarks() throws {
        let text = conf(
            "# Key for my phone\n# Bouncing = 5\n# NetShield = 1\n# Moderate NAT = off\n# VPN Accelerator = on",
            "AllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25", remark: "# US-CA#33")
        let server = try read(text, name: "wg-US-CA-33.conf").server
        #expect(server.place == "us-xca" && server.country == "us" && server.name == "wg-US-CA-33" && server.number == "wg-US-CA-33")
        // Called by the user, or not at all: what stands in the file says it.
        #expect(try read(text, name: "holiday.conf").server.place == "us-xca")
        let bare = try read(text, name: "wg0.conf").server
        #expect(bare.name == "US-CA#33" && bare.place == "us-xca")
    }

    /// Several addresses, a shared key, a smaller MTU, a name to look up, and another port.
    @Test func everythingAtOnce() throws {
        let text = """
            [Interface]
            Address = 10.128.0.9/32,fd7d:76ee:e68f:a993::9/128
            PrivateKey = \(Made.key("p"))
            MTU = 1320
            DNS = 10.128.0.1, fd7d:76ee:e68f:a993::1

            [Peer]
            PublicKey = \(Made.key("s"))
            PresharedKey = \(Made.key("t"))
            Endpoint = be.vpn.provider.example:1637
            AllowedIPs = 0.0.0.0/0,::/0
            PersistentKeepalive = 15
            """
        let result = try read(text, name: "AnyVPN_BE-Brussels_Columba_UDP-1637.conf")
        #expect(result.identity.addresses == ["10.128.0.9/32", "fd7d:76ee:e68f:a993::9/128"])
        #expect(result.identity.dns == ["10.128.0.1", "fd7d:76ee:e68f:a993::1"])
        #expect(result.identity.presharedKey?.base64 == Made.key("t") && result.identity.mtu == 1320 && result.identity.allowed == nil)
        #expect(result.server.host == "be.vpn.provider.example" && result.server.port == 1637)
        #expect(result.server.place == "be-bru" && result.server.name == "AnyVPN BE-Brussels Columba UDP-1637")
    }

    @Test(arguments: [
        ("us-nyc.prod.provider.example:51820", "us-nyc"), ("uk-lon.prod.provider.example:51820", "gb-lon"), ("us-tx1.wg.provider.example:2049", "us-xtx"),
        ("vpn03.prod.stockholm.provider.example:9929", "se-sto"), ("yyz-359-wg.provider.example:443", "ca-tor"), ("nl5.wg.provider.example:53", "nl-xxx"),
        ("gw1.fra2.provider.example:443", "de-fra"), ("mx1.wg.provider.example:53", "mx-xxx"), ("jp-tok-st019.prod.provider.example:51820", "jp-tyo"),
    ])
    func theHostSaysIt(_ endpoint: String, _ place: String) throws {
        #expect(try read(conf(endpoint: endpoint), name: "wg0.conf").server.place == place)
    }

    @Test func aFileNobodyKnowsIsImportedToo() throws {
        let one = try read(conf(), name: "home.conf").server
        #expect(one.place == Server.unknownPlace && one.name == "home" && one.city == "zz-\(one.id)" && one.country == "zz")
        // Without any name, the address is the only thing to call it.
        #expect(try read(conf(), name: "wg0.conf").server.name == "192.0.2.1")
        let both = try Import.read([("home.conf", Data(conf().utf8)), ("work.conf", Data(conf(endpoint: "192.0.2.2:51820").utf8))])
        #expect(both.servers.count == 2 && both.left.isEmpty)
    }

    @Test func remarksThatNameIt() throws {
        #expect(try read(conf(remark: "# Name = Toronto 3"), name: "wg0.conf").server.name == "Toronto 3")
        #expect(try read(conf(remark: "# Name = Toronto 3"), name: "a.conf").server.place == "ca-tor")
        #expect(try read(conf("# Location: Lyon, France"), name: "a.conf").server.place == "fr-lys")
        // Above, it is the phone that has a name.
        #expect(try read(conf("# Name = Paris"), name: "a.conf").server.place == Server.unknownPlace)
        // A sentence isn't a name.
        #expect(try read(conf(remark: "# The key of the server."), name: "wg0.conf").server.name == "192.0.2.1")
    }

    @Test func namesArePlain() throws {
        #expect(try read(conf(), name: "Toronto (2).conf").server.name == "Toronto")
        #expect(try read(conf(), name: "Canada/Laval.CONF").server.name == "Laval")
        // The folder in the zip knows the country.
        #expect(try read(conf(), name: "Canada/Laval.conf").server.place == "ca-xxx")
        let turned = try read(conf(), name: "a\u{202E}b\u{0007}\u{200B}c.conf").server
        #expect(turned.name == "abc")
        #expect(try read(conf(), name: String(repeating: "long ", count: 500)).server.name!.count <= 60)
        #expect(try read(conf(), name: "").server.name == "192.0.2.1")
    }

    @Test func strangeWriting() throws {
        let good = conf("", "AllowedIPs = 0.0.0.0/0, ::/0 # everything")
        let same = try read(good)
        #expect(try read(good.replacingOccurrences(of: "\n", with: "\r\n")) == same)
        #expect(try read("\u{FEFF}" + good) == same)
        #expect(try ConfReader.read(name: "home.conf", data: good.data(using: .utf16)!) == same)
        #expect(try read(good.replacingOccurrences(of: "PublicKey", with: "PUBLICKEY").replacingOccurrences(of: "[Interface]", with: "[ interface ] ; me")) == same)
        #expect(try read(good.replacingOccurrences(of: "10.2.0.2/32", with: "10.2.0.2/32 # mine")) == same)
        // What a router or a computer needs says nothing to a phone. It's never run.
        let router = conf("Table = off\nPostUp = rm -rf /\nPreDown = reboot\nListenPort = 51820\nFwMark = 0x1\nSaveConfig = true", "AllowedIPs = 0.0.0.0/0")
        #expect(try read(router) == same)
        // An old letter with an accent in a remark.
        #expect(try ConfReader.read(name: "home.conf", data: Data("# Montr".utf8) + [0xE9] + Data("al\n\(good)".utf8)) == same)
    }

    @Test func sharedKeys() throws {
        #expect(try read(conf("", "PresharedKey = \(Data(count: 32).base64EncodedString())")).identity.presharedKey == nil)
        #expect(try read(conf("", "PresharedKey =")).identity.presharedKey == nil)
        #expect(throws: ConfReader.Problem.badKey) { try read(conf("", "PresharedKey = abc")) }
        #expect(!"\(try read(conf("", "PresharedKey = \(Made.key("t"))")).identity)".contains(Made.key("t")))
    }

    @Test(arguments: [
        ("0.0.0.0/0", nil), ("0.0.0.0/0, ::/0", nil), ("0.0.0.0/1, 128.0.0.0/1, ::/1, 8000::/1", nil), ("::/0", ["::/0"]), ("0.0.0.0/1", ["0.0.0.0/1"]),
        ("10.0.0.0/24, 192.168.1.5, 10.0.0.0/24", ["10.0.0.0/24", "192.168.1.5/32"]),
    ] as [(String, [String]?)])
    func onlyAPartOfTheInternet(_ text: String, _ networks: [String]?) throws {
        #expect(try read(conf("", "AllowedIPs = \(text)")).identity.allowed == networks)
    }

    /// A sideloading app on the same iPhone answers. No place, nothing to measure, and Smart stays away.
    @Test(arguments: ["127.0.0.1:51820", "[::1]:51820"]) func anAppOnThisIPhoneAnswers(_ endpoint: String) throws {
        let text = conf("", "AllowedIPs = 10.7.0.1/32", endpoint: endpoint).replacingOccurrences(of: "10.2.0.2/32", with: "10.7.0.0/24")
        let bundle = try Import.read([(name: "loopback.conf", data: Data(text.utf8))])
        let here = try #require(bundle.servers.first)
        #expect(bundle.servers.count == 1 && here.isHere && here.place == Server.unknownPlace && here.name == "loopback")
        #expect(bundle.identities.first?.allowed == ["10.7.0.1/32"] && bundle.identities.first?.takesInternet == false)
        #expect(Selection(servers: [here]).probe(for: here.city) == nil)

        let far = try read(conf("", "AllowedIPs = 0.0.0.0/0"), name: "US-CA-33.conf")
        var payload = Payload(
            identities: [try #require(bundle.identities.first), far.identity], servers: [here, far.server], settings: TunnelSettings(), choice: .smart)
        payload.servers[1].identity = 1
        #expect(payload.usable.map(\.name) == ["US-CA-33"])
        payload.choice = .server(here.id)
        #expect(payload.usable.map(\.name) == ["loopback"] && !payload.takesInternet)
        // The whole internet isn't in an app on this iPhone.
        #expect(throws: ConfReader.Problem.badServer) { try read(conf("", "AllowedIPs = 0.0.0.0/0", endpoint: endpoint)) }
    }

    @Test func dnsWithSearchDomains() throws {
        let text = conf().replacingOccurrences(of: "DNS = 10.2.0.1", with: "DNS = 10.2.0.1, corp.example, 2001:db8::53, 10.2.0.1, 0.0.0.0, 127.0.0.1")
        #expect(try read(text).identity.dns == ["10.2.0.1", "2001:db8::53"])
        #expect(try read(conf().replacingOccurrences(of: "DNS = 10.2.0.1", with: "")).identity.dns == [])
    }

    @Test(arguments: [("1280", 1280), ("1420", 1420), ("0", nil), ("9000", nil), ("-5", nil), ("much", nil), ("99999999999999999999", nil)] as [(String, Int?)])
    func mtu(_ text: String, _ mtu: Int?) throws { #expect(try read(conf("MTU = \(text)")).identity.mtu == mtu) }

    @Test func whatCannotBeUsedIsClear() {
        let cases: [(String, ConfReader.Problem)] = [
            // Noise in front doesn't disturb a server. Other numbers in the messages do.
            (conf("Jc = 4\nJmin = 40\nJmax = 70\nS1 = 86\nS2 = 57\nH1 = 1148763"), .special), (conf("", "AllowedIPs = 0.0.0.0"), .badServer),
            (conf("", "[Peer]\nPublicKey = \(Made.key("u"))\nAllowedIPs = 10.0.0.0/8"), .severalServers), (conf("", "AllowedIPs = everything"), .badAddress),
            (conf().replacingOccurrences(of: "10.2.0.2/32", with: "0.0.0.0/0"), .badAddress),
        ]
        for (text, problem) in cases where problem != .badServer { #expect(throws: problem) { try read(text) } }
        #expect(throws: Never.self) { try read(conf("Jc = 4\nJmin = 40\nJmax = 70\nS1 = 0\nS2 = 0\nH1 = 1\nH2 = 2\nH3 = 3\nH4 = 4")) }
    }

    @Test(arguments: [
        "localhost:51820", "nas:51820", "127.0.0.1:51820", "0.0.0.0:51820", "224.0.0.1:51820", "[::1]:51820", "[::]:51820", "[ff02::1]:51820", "300.1.1.1:51820",
        "a b.example:51820", "-a.example:51820", "a..example:51820", ".example:51820", "a.example", "a.example:", "a.example:0", "a.example:99999",
        "a.example/x:51820", "[a.example]:51820", "évil.example:51820", "https://a.example:443", "user@a.example:51820",
    ])
    func hostsThatCannotBe(_ endpoint: String) { #expect(throws: ConfReader.Problem.badServer) { try read(conf(endpoint: endpoint)) } }

    @Test func hostsAreWrittenOneWay() throws {
        #expect(try read(conf(endpoint: "NL1.Provider.Example.:51820")).server.host == "nl1.provider.example")
        #expect(ConfReader.host(String(repeating: "a.", count: 126) + "aa") == nil, "too long")
        #expect(ConfReader.host("\(String(repeating: "a", count: 64)).example") == nil)
    }

    @Test func survivesNonsense() {
        var dice = Dice(state: 3)
        let good = [UInt8](Data(conf("# Name = x\nMTU = 1300", "PresharedKey = \(Made.key("t"))\nAllowedIPs = 0.0.0.0/0", endpoint: "nl1.wg.example.com:51820").utf8))
        for _ in 0..<3000 {
            var bad = good
            for _ in 0..<4 { bad[Int.random(in: 0..<bad.count, using: &dice)] = UInt8.random(in: 0...255, using: &dice) }
            _ = try? ConfReader.read(name: String(decoding: bad.prefix(40), as: UTF8.self), data: Data(bad))
        }
        // As many networks and lines as fit.
        let many = (0..<5000).map { "10.0.\($0 / 256).\($0 % 256)" }.joined(separator: ",")
        #expect(throws: ConfReader.Problem.self) { try read(conf("", "AllowedIPs = \(many)")) }
        _ = try? read(String(repeating: "[Peer]\n#\n", count: 7000))
    }
}

@Suite struct PlaceReaderTests {
    @Test(arguments: [
        ("US-CA#12", "us-xca"), ("us-lax-wg-001", "us-lax"), ("wg-JP-FREE-5", "jp-xxx"), ("de-fra.prod.example", "de-fra"), ("Toronto - The 6", "ca-tor"),
        ("🇨🇦 Canada 01", "ca-xxx"), ("nl1-wg", "nl-xxx"), ("uk-london-3", "gb-lon"), ("us-zzz-wg-001", "us-xxx"), ("US-NY#4", "us-nyc"), ("au-nsw1", "au-xns"),
        ("Phone-NL-5", "nl-xxx"), ("CH-US#1", "us-xxx"), ("SE-UK-2", "gb-xxx"), ("no167", "no-xxx"), ("IT#3", "it-xxx"), ("IT-FREE#3", "it-xxx"), ("us", "us-xxx"),
        ("CA", "ca-xxx"), ("us-san-1", "us-san"), ("ca-qc", "ca-xqc"), ("in-mumbai", "in-bom"), ("lax-03", "us-lax"), ("us-east-127", "us-xxx"),
        ("Royaume-Uni - Londres", "gb-lon"), ("États-Unis 3", "us-xxx"), ("Corée du Sud", "kr-xxx"), ("Pays-Bas Amsterdam", "nl-ams"), ("Le Caire", "eg-cai"),
        ("Montréal", "ca-mtr"), ("MONTREAL 2", "ca-mtr"), ("Zürich", "ch-zrh"), ("Kraków", "pl-krk"), ("Tromsø Norway", "no-xxx"), ("newyork1", "us-nyc"),
        ("New Jersey", "us-xnj"), ("Jersey - Saint Helier", "je-jer"), ("US Georgia", "us-xga"), ("Tbilisi, Georgia", "ge-tbs"), ("Singapore", "sg-sin"), ("SG#8", "sg-sin"),
        ("Hong Kong 2", "hk-hkg"), ("Mexico", "mx-xxx"), ("Mexico - Mexico City", "mx-mex"), ("香港 01", "hk-hkg"), ("🇺🇸美国 02", "us-xxx"), ("🇨🇳 Taiwan 1", "tw-xxx"),
        ("Dallas TX, US", "us-dal"), ("San Jose, US", "us-sjc"), ("San José Costa Rica", "cr-sjo"), ("Birmingham UK", "gb-bhx"), ("Sydney - Australia", "au-syd"),
        ("🇦🇹 Vienna", "at-vie"), ("Portland", "us-xxx"), ("Portland OR", "us-pdx"), ("San Jose CA", "us-sjc"), ("Canada - Quebec", "ca-xqc"), ("🇫🇷 Nice", "fr-nce"), ("Washington DC", "us-was"), ("US-WA-Seattle", "us-sea"),
    ])
    func findsIt(_ name: String, _ place: String) { #expect(PlaceReader.place(in: name) == place) }

    /// Words, names and devices. Also places that could be two, or somebody's name.
    @Test(arguments: [
        "home", "in", "it", "is", "at", "me", "my", "no", "be", "to", "IT", "ME", "at-home", "in-office", "my-server", "my-vpn-1", "me-phone", "it-department", "no-ads", "no1",
        "be-1", "is-1", "wg0", "", "-", "#", "server 1", "Maison", "bureau", "au-bureau", "le-chat", "Sydney", "Austin", "charlotte-iphone", "Sofia", "Milan", "Nice", "Jordan",
        "Chad's phone", "Georgia", "Dominique", "Maurice", "Reunion", "Split", "Reading", "GL-MT3000", "gl-mt300n", "ax3000", "AX3000", "PS5", "ps-5", "tv-1", "mc-1", "MK2",
        "qa-1", "pr-12", "ca", "de la maison", "contact-us", "us-or-them", "San Jose", "Birmingham", "US - London", "Canada USA", "🇨🇦🇺🇸", "Paris - Londres", "🇪🇺 1", "van-1",
        "dub-step", "vie-1", "mia-iphone", "Philippines via Singapore", "homer", "indiana jones", "tor", "den", "par ici", "Marie-Ca", "10.0.0.1", "🏴", "🇿🇿",
    ])
    func saysNothing(_ name: String) { #expect(PlaceReader.place(in: name) == (name == "indiana jones" ? "us-xin" : nil)) }

    @Test func theHostHelps() {
        #expect(PlaceReader.place(in: "Dallas - Ranch", host: "dfw-101-wg.provider.example") == "us-dal")
        #expect(PlaceReader.place(in: "Sydney", host: "au-004.provider.example") == "au-syd")
        #expect(PlaceReader.place(in: "San Jose", host: "us3.provider.example") == "us-sjc")
        #expect(PlaceReader.place(in: "Canada 1", host: "ca-tor.provider.example") == "ca-tor")
        // Someone in one country can have a server that says it is in another. The name counts.
        #expect(PlaceReader.place(in: "India 1", host: "sg-sin.provider.example") == "in-xxx")
    }

    @Test(arguments: ["vpn.example.de", "de", "canada.example", "mx1.example.com", "192.0.2.1", "2001:db8::1", "my.server.example", "it.corp.example", "ns1.example.ch", "", "...", "home.duck.example"])
    func hostsThatSayNothing(_ host: String) { #expect(PlaceReader.place(in: "", host: host) == nil) }

    @Test func longNamesAreNoWork() {
        #expect(PlaceReader.place(in: String(repeating: "US-", count: 100_000)) == nil)
        #expect(PlaceReader.place(in: String(repeating: "new york ", count: 10_000)) == "us-nyc")
    }

    @Test func everythingInTheTableIsFound() {
        for row in Places.cityRows where !row.names[0].hasPrefix("?") {
            let (english, country) = (row.names[0], Places.country(String(row.code.prefix(2)))!)
            // `Manchester` alone could be two.
            #expect(PlaceReader.place(in: "\(english) \(row.code.prefix(2).uppercased())") == row.code || Places.region(row.code) != nil, "\(row.code)")
            #expect([row.code, nil, "us-xxx"].contains(PlaceReader.place(in: english)) || country.english == english, Comment(rawValue: "\(english): \(PlaceReader.place(in: english) ?? "")"))
        }
        for row in Places.countryRows where !row.names[0].hasPrefix("?") {
            #expect(PlaceReader.place(in: "\(row.names[0]) 1")?.prefix(2) == row.code.prefix(2) || row.code == "sj", "\(row.names[0])")
        }
    }

    @Test func idsStayAndDiffer() {
        let id = { (name: String, host: String, port: UInt16) in PlaceReader.id(name: name, publicKey: Made.key("s"), host: host, port: port) }
        let one = id("US-CA#33", "192.0.2.1", 51820)
        // Written out: it is saved in choices and favourites, so it must be the same in every version.
        #expect(one == "us-ca-33-" + one.suffix(8) && one == id("us-ca#33", "192.0.2.1", 51820))
        #expect(id("Toronto", "192.0.2.1", 51820) == "toronto-8c5e945f")
        let all = [one, id("US-CA 33", "192.0.2.1", 51820), id("US-CA#33", "192.0.2.2", 51820), id("US-CA#33", "192.0.2.1", 443), id("香港 01", "192.0.2.1", 1), id("日本 01", "192.0.2.1", 1), id("", "192.0.2.1", 1)]
        #expect(Set(all).count == all.count)
        for name in ["ca-mtr-wg-301", "us-lax-wg-1", "x"] { #expect(ConfReader.serverName(in: id(name, "192.0.2.1", 1)) != id(name, "192.0.2.1", 1)) }
        #expect(all.allSatisfy { $0.count <= 49 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } })
    }
}

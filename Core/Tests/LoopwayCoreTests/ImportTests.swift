import Foundation
import Testing

@testable import LoopwayCore

@Suite struct InflateTests {
    private func bytes(_ text: String) -> [UInt8] { [UInt8](Data(base64Encoded: text)!) }

    @Test func understandsZlib() throws {
        let lines = (0..<400).map { "server \($0) is in city \($0 % 7)\n" }.joined()
        #expect(try Inflate.unpack(bytes(Packed.dynamic), limit: 1 << 20) == Array(lines.utf8))
        #expect(try Inflate.unpack(bytes(Packed.fixed), limit: 100) == Array("hello hello hello hello".utf8))
    }

    @Test func stopsAtTheLimit() {
        #expect(throws: Inflate.Problem.tooLarge) { try Inflate.unpack(bytes(Packed.bomb), limit: 64 << 10) }
        #expect(throws: Inflate.Problem.tooLarge) { try Inflate.unpack(bytes(Packed.fixed), limit: 10) }
    }

    @Test func survivesNonsense() {
        // Cut off everywhere, and with every byte changed: an error or an answer, never a crash.
        let good = bytes(Packed.dynamic)
        for end in 0..<good.count { #expect(throws: Inflate.Problem.self) { try Inflate.unpack(Array(good[..<end]), limit: 1 << 16) } }
        var dice = Dice(state: 7)
        for _ in 0..<3000 {
            var bad = good
            bad[Int.random(in: 0..<bad.count, using: &dice)] = UInt8.random(in: 0...255, using: &dice)
            _ = try? Inflate.unpack(bad, limit: 1 << 16)
            _ = try? Inflate.unpack((0..<60).map { _ in UInt8.random(in: 0...255, using: &dice) }, limit: 1 << 16)
        }
    }
}

@Suite struct ZipTests {
    private let all: (String) -> Bool = { _ in true }

    @Test func readsStoredAndPacked() throws {
        let text = Data("hello hello hello hello".utf8)
        let zip = Made.zip([("folder/a.conf", text), ("b.conf", text), ("folder/", Data()), ("__MACOSX/._a.conf", text), (".hidden", text)],
            packed: ["b.conf": [UInt8](Data(base64Encoded: Packed.fixed)!)])
        #expect(try ZipReader.read(zip, isWanted: all) == [.init(name: "a.conf", data: text), .init(name: "b.conf", data: text)])
    }

    @Test func onlyTheNameCounts() throws {
        let zip = Made.zip([("../../../etc/x.conf", Data("a".utf8)), ("..\\y.conf", Data("a".utf8))])
        #expect(try ZipReader.read(zip, isWanted: all).map(\.name) == ["x.conf", "y.conf"])
    }

    @Test func refusesWhatIsTooLarge() {
        let bomb = Made.zip([("a.conf", Data(count: 60000))], packed: ["a.conf": [UInt8](Data(base64Encoded: Packed.bomb)!)])
        #expect(throws: ZipReader.Problem.tooLarge) { try ZipReader.read(bomb, isWanted: all) }
        #expect(throws: ZipReader.Problem.tooLarge) { try ZipReader.read(Made.zip([("a.conf", Data(count: 100_000))]), isWanted: all) }
        var limits = ZipReader.Limits()
        limits.entries = 2
        let three = Made.zip([("a", Data()), ("b", Data()), ("c", Data())])
        #expect(throws: ZipReader.Problem.tooLarge) { try ZipReader.read(three, limits: limits, isWanted: all) }
        limits = .init()
        limits.total = 5
        #expect(throws: ZipReader.Problem.tooLarge) { try ZipReader.read(Made.zip([("a", Data(count: 3)), ("b", Data(count: 3))]), limits: limits, isWanted: all) }
        limits = .init()
        limits.archive = 10
        #expect(throws: ZipReader.Problem.tooLarge) { try ZipReader.read(three, limits: limits, isWanted: all) }
    }

    @Test func refusesLockedDamagedAndOther() {
        #expect(throws: ZipReader.Problem.locked) { try ZipReader.read(Made.zip([("a", Data("x".utf8))], flags: 1), isWanted: all) }
        #expect(throws: ZipReader.Problem.notAZip) { try ZipReader.read(Data("PK not really".utf8), isWanted: all) }
        #expect(throws: ZipReader.Problem.notAZip) { try ZipReader.read(Data(), isWanted: all) }
        // The content no longer fits its checksum.
        var zip = Made.zip([("a", Data("hello".utf8))])
        zip[zip.firstIndex(of: UInt8(ascii: "h"))!] = 0
        #expect(throws: ZipReader.Problem.damaged) { try ZipReader.read(zip, isWanted: all) }
    }

    @Test func survivesNonsense() {
        let good = Made.zip([("ca-mtr-wg-001.conf", Data(Made.conf().utf8)), ("b.conf", Data("hello hello hello hello".utf8))],
            packed: ["b.conf": [UInt8](Data(base64Encoded: Packed.fixed)!)])
        for end in 0..<good.count { _ = try? ZipReader.read(good.prefix(end), isWanted: all) }
        var dice = Dice(state: 3)
        for _ in 0..<4000 {
            var bad = good
            for _ in 0..<3 { bad[Int.random(in: 0..<bad.count, using: &dice)] = UInt8.random(in: 0...255, using: &dice) }
            _ = try? ZipReader.read(bad, isWanted: all)
        }
    }
}

@Suite struct ConfTests {
    private func read(_ text: String, name: String = "ca-mtr-wg-301.conf") throws -> ConfReader.Result {
        try ConfReader.read(name: name, data: Data(text.utf8))
    }

    @Test func readsAMullvadFile() throws {
        let result = try read(Made.conf())
        #expect(result.server == Server(id: "ca-mtr-wg-301", publicKey: Made.key("s"), host: "192.0.2.1", port: 51820))
        #expect(result.server.country == "ca" && result.server.city == "ca-mtr" && result.server.number == "301")
        #expect(result.identity.key.base64 == Made.key("p"))
        #expect(result.identity.addresses == ["10.99.1.2/32", "fc00:bbbb:bbbb:bb01::1:2/128"])
        #expect(result.identity.dns == ["10.64.0.1"])
    }

    @Test func toleratesOtherWriting() throws {
        let text = Made.conf().replacingOccurrences(of: " = ", with: "=").replacingOccurrences(of: "\n", with: "\r\n").uppercasedKeys()
        #expect(try read(text) == read(Made.conf()))
        #expect(try read("\u{FEFF}" + Made.conf(endpoint: "[2001:db8::1]:443")).server.host == "2001:db8::1")
    }

    @Test(arguments: [
        ("ca-mtr-wg-301.conf", "ca-mtr-wg-301"), ("ca-mtr-wg-301 (1).conf", "ca-mtr-wg-301"), ("US-LAX-WG-002.CONF", "us-lax-wg-002"),
        ("mullvad_se-sto-wg-1.conf", "se-sto-wg-1"),
    ])
    func findsTheName(_ file: String, _ id: String) { #expect(ConfReader.serverName(in: file) == id) }

    @Test(arguments: ["home.conf", "xca-mtr-wg-301.conf", "ca-mtr-wg-.conf", "ca-mtr-wg-12345.conf", "", "ça-mtr-wg-1"])
    func refusesOtherNames(_ file: String) { #expect(ConfReader.serverName(in: file) == nil) }

    @Test func saysWhatIsWrong() {
        let good = Made.conf()
        let cases: [(String, ConfReader.Problem)] = [
            ("", .noKey), ("\0", .notText), (good.replacingOccurrences(of: "PrivateKey", with: "Private"), .noKey),
            (good.replacingOccurrences(of: Made.key("p"), with: "abc"), .badKey),
            (good.replacingOccurrences(of: Made.key("p"), with: Data(count: 32).base64EncodedString()), .badKey),
            (good.replacingOccurrences(of: "Address", with: "Adress"), .noAddress),
            (good.replacingOccurrences(of: "10.99.1.2/32", with: "10.99.1.2/33"), .badAddress),
            (good.replacingOccurrences(of: "10.99.1.2/32", with: "10.99.1.256"), .badAddress),
            (good.replacingOccurrences(of: "[Peer]", with: "[Pear]"), .noServer), (good + "\n" + good, .noServer),
            (Made.conf(endpoint: "192.0.2.1"), .badServer), (Made.conf(endpoint: "192.0.2.1:0"), .badServer),
            (Made.conf(endpoint: "192.0.2.1:70000"), .badServer), (Made.conf(endpoint: "evil.example:51820"), .badServer),
            (Made.conf(endpoint: "2001:db8::1:51820"), .badServer), (Made.conf(endpoint: "[192.0.2.1]:51820"), .badServer),
            (good.replacingOccurrences(of: Made.key("s"), with: "short"), .badServer),
        ]
        for (text, problem) in cases {
            #expect(throws: problem) { try read(text) }
        }
        #expect(throws: ConfReader.Problem.notText) { try ConfReader.read(name: "ca-mtr-wg-301.conf", data: Data([0xFF, 0xFE, 0x00])) }
        #expect(throws: ConfReader.Problem.unknownName) { try read(good, name: "home.conf") }
    }

    @Test func neverRunsAnything() throws {
        let text = Made.conf().replacingOccurrences(of: "[Peer]", with: "PostUp = rm -rf /\nPreSharedKey = x\n[Peer]")
        #expect(try read(text) == read(Made.conf()))
    }

    @Test func survivesNonsense() {
        var dice = Dice(state: 11)
        let good = [UInt8](Data(Made.conf().utf8))
        for _ in 0..<3000 {
            var bad = good
            for _ in 0..<4 { bad[Int.random(in: 0..<bad.count, using: &dice)] = UInt8.random(in: 0...255, using: &dice) }
            _ = try? ConfReader.read(name: "ca-mtr-wg-301.conf", data: Data(bad))
        }
    }
}

extension String {
    fileprivate func uppercasedKeys() -> String {
        replacingOccurrences(of: "PrivateKey", with: "PRIVATEKEY").replacingOccurrences(of: "[Peer]", with: "[PEER]")
            .replacingOccurrences(of: "Endpoint", with: "endpoint")
    }
}

@Suite struct ImporterTests {
    private func file(_ id: String, key: Character = "p") -> (String, Data) { ("\(id).conf", Data(Made.conf(key: key).utf8)) }

    @Test func aWholeZip() throws {
        // As many as in a real one.
        let files = (1...524).map { file("ca-mtr-wg-\($0)") }
        let result = try Import.read([(name: "mullvad.zip", data: Made.zip(files + [("readme.txt", Data("hi".utf8))]))])
        #expect(result.servers.count == 524 && result.left.isEmpty)
        #expect(result.identities.map(\.key.base64) == [Made.key("p")])
        #expect(Set(result.servers.map(\.file)) == ["mullvad.zip"])
    }

    @Test func singleFilesAddUp() throws {
        let old = try Import.read([file("ca-mtr-wg-301")])
        let new = try Import.read([file("us-lax-wg-002"), file("ca-mtr-wg-301")])
        #expect(new.added(to: old).servers.map(\.id) == ["ca-mtr-wg-301", "us-lax-wg-002"])
        #expect(new.added(to: nil) == new)
    }

    @Test func eachServerKeepsItsOwnKey() throws {
        let both = try Import.read([file("ca-mtr-wg-301"), file("us-nyc-wg-001", key: "q")])
        #expect(both.servers.map { both.identity(of: $0)?.key.base64 } == [Made.key("p"), Made.key("q")])
        // The same in two steps, and in the other order.
        let more = try Import.read([file("us-nyc-wg-001", key: "q")]).added(to: try Import.read([file("ca-mtr-wg-301")]))
        #expect(more.servers.map { more.identity(of: $0)?.key.base64 } == [Made.key("p"), Made.key("q")])
    }

    @Test func aNewKeyForAServerEndsTheOldOne() throws {
        let old = try Import.read([file("ca-mtr-wg-301"), file("ca-tor-wg-001"), file("us-nyc-wg-001", key: "r")])
        let all = try Import.read([file("ca-mtr-wg-301", key: "q")]).added(to: old)
        #expect(all.servers.map(\.id) == ["ca-mtr-wg-301", "us-nyc-wg-001"], "Toronto had the key that is gone")
        #expect(all.identities.count == 2)
    }

    @Test func oneFileCanGo() throws {
        let zip = Made.zip([file("ca-mtr-wg-301"), file("ca-tor-wg-001")])
        let all = try Import.read([("one.zip", zip), file("us-nyc-wg-001", key: "q")])
        #expect(all.without(file: "one.zip")?.servers.map(\.id) == ["us-nyc-wg-001"])
        #expect(all.without(file: "one.zip")?.identities.map(\.key.base64) == [Made.key("q")])
        #expect(all.without(file: "us-nyc-wg-001.conf")?.without(file: "one.zip") == nil)
    }

    /// Saved by 0.2.x: nothing about identities, places or files.
    @Test func oldServersStillFit() throws {
        let json = #"[{"id":"ca-mtr-wg-301","publicKey":"\#(Made.key("s"))","host":"192.0.2.1","port":51820}]"#
        let servers = try JSONDecoder().decode([Server].self, from: Data(json.utf8))
        let old = Import(identities: [Identity(key: SecretKey(base64: Made.key("p"))!, addresses: ["10.99.1.2/32"], dns: [])], servers: servers)
        #expect(servers[0].city == "ca-mtr" && servers[0].number == "301" && old.identity(of: servers[0]) == old.identities[0])
        #expect(try Import.read([file("us-lax-wg-002")]).added(to: old).servers.count == 2)
    }

    @Test func aPlaceNobodyKnowsIsOneOfItsOwn() {
        let server = Server(id: "home", publicKey: Made.key("s"), host: "192.0.2.1", port: 51820, place: Server.unknownPlace, name: "Home")
        #expect(server.city == "zz-home" && server.country == "zz" && server.number == "Home")
    }

    @Test func leavesOutWhatItCannotRead() throws {
        let result = try Import.read([file("ca-mtr-wg-301"), ("us-lax-wg-002.conf", Data("nonsense".utf8))])
        #expect(result.servers.count == 1 && result.left.count == 1)
    }

    @Test func saysWhatIsWrong() {
        #expect(throws: Import.Problem.nothingFound) { try Import.read([]) }
        #expect(throws: Import.Problem.nothingFound) { try Import.read([("a.zip", Made.zip([("readme.txt", Data())]))]) }
        #expect(throws: Import.Problem.notAZip) { try Import.read([("a.zip", Data("hello".utf8))]) }
        #expect(throws: Import.Problem.unreadable("home.conf", .unknownName)) { try Import.read([("home.conf", Data(Made.conf().utf8))]) }
    }
}

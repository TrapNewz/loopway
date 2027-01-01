import Foundation
import Testing

@testable import LoopwayCore

@Suite struct LibraryTests {
    private func read(_ name: String, _ ids: [String], key: Character = "p", server: Character = "s", host: String = "192.0.2.1") throws -> Import {
        let files = ids.map { ("\($0).conf", Data(Made.conf(key: key, server: server, endpoint: "\(host):51820").utf8)) }
        return try Import.read([(name, files.count == 1 && name.hasSuffix(".conf") ? files[0].1 : Made.zip(files))])
    }

    @Test func twoDevicesOfOneProviderStayApart() throws {
        var all = Library()
        #expect(try all.add(read("phone.zip", ["ca-mtr-wg-301", "us-lax-wg-101"], key: "p")) == ["phone.zip"])
        #expect(try all.add(read("tablet.zip", ["ca-mtr-wg-301"], key: "q")) == ["tablet.zip"])
        #expect(all["phone.zip"]?.servers.count == 2)
        #expect(all["tablet.zip"]?.servers.map(\.id) == ["ca-mtr-wg-301"])
        #expect(all["tablet.zip"]?.identities.first?.key.base64 == Made.key("q"))
        // Together the newer one counts, as before there were profiles.
        #expect(all.content(of: ["phone.zip", "tablet.zip"])?.identities.map(\.key.base64) == [Made.key("q")])
    }

    @Test func savingAndLoadingChangesNothing() throws {
        var all = Library()
        try all.add(read("phone.zip", ["ca-mtr-wg-301", "us-lax-wg-101"], key: "p"))
        try all.add(read("tablet.zip", ["ca-mtr-wg-301"], key: "q"))
        try all.add(read("home.conf", ["home"], key: "h", server: "h", host: "192.0.2.9"))
        let saved = try #require(all.all)
        #expect(saved.servers.count == 4)
        #expect(Library(saved) == all)
    }

    @Test func theSameFileOnceMoreIsNoOther() throws {
        var all = Library()
        try all.add(read("a.zip", ["ca-mtr-wg-301"], key: "p"))
        // Under the same name with another key: a new one from the same provider.
        #expect(try all.add(read("a.zip", ["ca-mtr-wg-301", "us-lax-wg-101"], key: "q")) == ["a.zip"])
        #expect(all.files.count == 1)
        #expect(all["a.zip"]?.identities.map(\.key.base64) == [Made.key("q")])
        // A second download of the same.
        #expect(try all.add(read("a (1).zip", ["ca-mtr-wg-301", "us-lax-wg-101"], key: "q")) == ["a.zip"])
        #expect(all.names == ["a.zip"])
        #expect(all["a.zip"]?.servers.allSatisfy { $0.file == "a.zip" } == true)
    }

    @Test func twoOthersWithTheSameNameBothStay() throws {
        var all = Library()
        try all.add(read("wg0.conf", ["wg0"], key: "p", server: "s"))
        #expect(try all.add(read("wg0.conf", ["wg0"], key: "q", server: "t", host: "192.0.2.7")) == ["wg0 2.conf"])
        #expect(try all.add(read("wg0.conf", ["wg0"], key: "r", server: "u", host: "192.0.2.8")) == ["wg0 3.conf"])
        #expect(all.content(of: all.names)?.servers.count == 3)
    }

    @Test func whatWasImportedBeforeIsTheSameTogether() throws {
        // As 0.3.0 kept it: all in one.
        var old = try read("phone.zip", ["ca-mtr-wg-301", "us-lax-wg-101"], key: "p")
        old = try read("wg0.conf", ["wg0"], key: "q", server: "t", host: "192.0.2.7").added(to: old)
        old = try Import.read([("home.conf", Data(Made.conf(key: "h", server: "h", endpoint: "192.0.2.9:51820").utf8))]).added(to: old)
        for place in old.servers.indices where old.servers[place].file == "wg0.conf" { old.servers[place].file = nil }
        let all = Library(old)
        #expect(all.files.count == 3)
        let again = try #require(all.content(of: all.names))
        #expect(Set(again.servers.map(\.id)) == Set(old.servers.map(\.id)))
        for server in old.servers {
            let now = try #require(again.servers.first { $0.id == server.id })
            #expect(again.identity(of: now) == old.identity(of: server) && now.host == server.host && now.file == server.file)
        }
    }

    @Test func aLoginCountsForAllThatShareTheSecret() throws {
        let text = OpenVPNTests.file("remote 192.0.2.1 1194", "auth-user-pass")
        var all = Library()
        try all.add(Import.read([("a.ovpn", Data(text.utf8))]))
        #expect(all["a.ovpn"]?.openVPN(ofFile: "a.ovpn")?.needsLogin == true)
        all = all.with(OpenVPN.Login(user: "made", password: "up"), forFile: "a.ovpn")
        #expect(all["a.ovpn"]?.openVPN(ofFile: "a.ovpn")?.needsLogin == false)
        // Again, and nobody has to type it again.
        try all.add(Import.read([("a.ovpn", Data(text.utf8))]))
        #expect(all.files.count == 1 && all["a.ovpn"]?.openVPN(ofFile: "a.ovpn")?.needsLogin == false)
        #expect(all.with(OpenVPN.Login(user: "x", password: "y"), forFile: "gone") == all)
    }
}

@Suite struct ProfileTests {
    private let dns = DNSChoice(overrides: true, server: .known(.quad9))

    @Test func anUpdateChangesNothing() throws {
        let one = Profiles(files: ["a.zip"], mode: .vpnOnly, dns: dns, choice: .city("ca-mtr"))
        #expect(one.all.count == 1 && one.current.files == ["a.zip"] && one.current.mode == .vpnOnly && one.current.dns == dns && one.current.choice == .city("ca-mtr"))
        let several = Profiles(files: ["a.zip", nil], mode: .dnsAndLoopback, dns: dns, choice: .smart)
        #expect(several.current.files == ["a.zip", nil] && several.current.mode == .dnsAndLoopback)
        #expect(several.all.dropFirst().map(\.files) == [["a.zip"], [nil]])
        #expect(several.all.dropFirst().allSatisfy { $0.mode == .vpnAndLoopback })
        #expect(Profiles(files: (0..<100).map { "\($0).conf" }, mode: .vpnOnly, dns: dns, choice: .smart).all.count == 1)
        #expect(Profiles(files: [], mode: .vpnOnly, dns: dns, choice: .smart).current.isWaiting)
    }

    @Test func savingAndLoading() throws {
        var all = Profiles(files: ["a.zip", nil], mode: .vpnOnly, dns: dns, choice: .server("x"))
        all.use(all.all[2].id)
        let text = try JSONEncoder().encode(all)
        #expect(try JSONDecoder().decode(Profiles.self, from: text) == all)
        // One that is in use but gone.
        let broken = String(decoding: text, as: UTF8.self).replacing("\"active\":\"\(all.active)\"", with: "\"active\":\"gone\"")
        #expect(try JSONDecoder().decode(Profiles.self, from: Data(broken.utf8)).active == all.all[0].id)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Profiles.self, from: Data(#"{"all":[],"active":""}"#.utf8)) }
    }

    @Test func theFirstFileGoesIntoTheEmptyOne() {
        var all = Profiles()
        #expect(all.took(["a.zip"], hasLoopback: false) == nil)
        #expect(all.all.count == 1 && all.current.files == ["a.zip"])
        // The next one is another, and what is in use stays.
        all.current.dns = dns
        let new = all.took(["b.zip"], hasLoopback: false)
        #expect(new?.files == ["b.zip"] && new?.dns == dns && all.current.files == ["a.zip"])
        // Once more: nothing new.
        #expect(all.took(["b.zip"], hasLoopback: false)?.id == new?.id)
        #expect(all.took(["a.zip"], hasLoopback: false) == nil)
        #expect(all.all.count == 2)
    }

    @Test func aFileDoesntEndADNSAlone() {
        var all = Profiles(Profile(mode: .dnsOnly, dns: dns))
        let new = all.took(["a.zip"], hasLoopback: true)
        #expect(all.current.mode == .dnsOnly && all.current.files.isEmpty)
        #expect(new?.mode == .vpnAndLoopback)
    }

    @Test func removingFiles() {
        var all = Profiles(files: ["a", "b"], mode: .vpnOnly, dns: dns, choice: .smart)
        all.put(Profile(id: "dns", mode: .dnsOnly))
        all.keepOnly(["b"])
        #expect(all.current.files == ["b"])
        #expect(all.all.map(\.files) == [["b"], ["b"], []])
        // The one in use loses its last file, and another one has some.
        all = Profiles(Profile(id: "1", files: ["a"]))
        all.put(Profile(id: "dns", mode: .dnsOnly))
        all.put(Profile(id: "2", files: ["b"]))
        all.keepOnly(["b"])
        #expect(all.active == "2" && all.all.map(\.id) == ["dns", "2"])
        // Nobody has: it waits for a file, and nothing goes on without the VPN that was wanted.
        all.keepOnly([])
        #expect(all.active == "2" && all.current.isWaiting)
    }

    @Test func withoutAnotherProfileTheOtherFilesAreUsed() {
        // The profile of "b" was deleted, its file wasn't.
        var all = Profiles(Profile(id: "1", files: ["a"]))
        all.keepOnly(["b"])
        #expect(all.active == "1" && all.current.files == ["b"])
        // A DNS alone stays one.
        all = Profiles(Profile(id: "dns", mode: .dnsOnly))
        all.keepOnly(["b"])
        #expect(all.current.files.isEmpty)
    }

    @Test func oneThatWaitsGetsTheFirstFileAlsoIfAnotherIsInUse() {
        var all = Profiles(Profile(id: "1", mode: .vpnOnly))
        all.put(Profile(id: "dns", mode: .dnsOnly, dns: dns))
        all.use("dns")
        #expect(all.took(["a.zip"], hasLoopback: true)?.id == "1")
        #expect(all.active == "dns" && all.all.count == 2 && all["1"]?.files == ["a.zip"] && all["1"]?.mode == .vpnAndLoopback)
    }

    /// Importing, removing and changing by chance. Whatever comes, no server gets the key of another
    /// file, nothing in use changes because of a new file, and what is in use has its files.
    @Test(arguments: 1...40) func byChance(_ seed: UInt64) throws {
        var dice = Dice(state: seed &* 7919)
        var library = Library()
        var profiles = Profiles()
        var keys: [String: Set<String>] = [:]
        for _ in 0..<40 {
            let was = (library, profiles)
            switch Int.random(in: 0...6, using: &dice) {
            case 0...2:
                let key = Character(UnicodeScalar(UInt8.random(in: 97...106, using: &dice)))
                // Few servers, so that several files have the same.
                let files = (0..<Int.random(in: 1...3, using: &dice)).map { _ in
                    let host = Int.random(in: 1...9, using: &dice)
                    keys["192.0.2.\(host)", default: []].insert(Made.key(key))
                    return ("ca-mtr-wg-30\(host).conf", Data(Made.conf(key: key, server: Character("\(host)"), endpoint: "192.0.2.\(host):51820").utf8))
                }
                let name = ["a", "b", "c"].randomElement(using: &dice)! + ".zip"
                let names = library.add(try Import.read([(name, Made.zip(files))]))
                _ = profiles.took(names, hasLoopback: false)
                if Set(names).isDisjoint(with: was.0.names), !was.1.current.isWaiting {
                    #expect(profiles.current == was.1.current)
                    #expect(library.content(of: profiles.current.files) == was.0.content(of: was.1.current.files))
                }
            case 3:
                library.remove(library.names.randomElement(using: &dice) ?? nil)
                profiles.keepOnly(library.names)
            case 4: profiles.remove(profiles.all.randomElement(using: &dice)!.id)
            case 5: profiles.use(profiles.all.randomElement(using: &dice)!.id)
            default:
                var one = Bool.random(using: &dice) ? profiles.current : Profile()
                one.files = library.names.filter { _ in Bool.random(using: &dice) }
                one.mode = one.files.isEmpty ? .dnsOnly : .vpnOnly
                profiles.put(one)
            }
            for file in library.files {
                for server in file.content.servers {
                    #expect(server.file == file.name && keys[server.host]?.contains(file.content.identity(of: server)?.key.base64 ?? "") == true)
                }
            }
            #expect(Set(library.names).count == library.files.count)
            #expect(profiles[profiles.active] != nil && profiles.all.allSatisfy { Set($0.files).isSubset(of: library.names) })
            #expect(library.isEmpty || !profiles.all.contains(where: \.isWaiting))
            if let all = library.all { #expect(Library(all).all.map { Set($0.identities) } == Set(all.identities)) } else { #expect(library.isEmpty) }
        }
    }

    @Test func removingProfiles() {
        var all = Profiles(Profile(id: "1"))
        all.remove("1")
        #expect(all.all.count == 1)
        all.put(Profile(id: "2"))
        all.put(Profile(id: "3"))
        all.remove("3")
        #expect(all.active == "1")
        all.remove("1")
        #expect(all.active == "2")
        all.use("gone")
        #expect(all.active == "2")
    }

    @Test func numbersOfOtherServersDontCount() {
        let (a, b) = (Made.servers("us-lax", "ca-mtr"), Made.servers("us-lax", "ca-tor"))
        var other = b
        for place in other.indices { other[place].host = "198.51.100.\(place)" }
        func payload(_ servers: [Server]) -> Payload { Payload(identities: [], servers: servers, settings: TunnelSettings(), choice: .smart) }
        #expect(payload(a).sameCities(as: payload(a)) == ["us-lax", "ca-mtr"])
        #expect(payload(other).sameCities(as: payload(a)).isEmpty)
    }
}

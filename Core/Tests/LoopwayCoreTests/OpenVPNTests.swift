import Foundation
import Testing

@testable import LoopwayCore

/// Files for OpenVPN. All of it is made up, and what stands between BEGIN and END is no key.
@Suite struct OpenVPNTests {
    static func pem(_ kind: String, _ letter: Character = "M") -> String {
        "-----BEGIN \(kind)-----\n\(String(repeating: letter, count: 64))\n-----END \(kind)-----"
    }
    static let keys = """
        <ca>
        \(pem("CERTIFICATE"))
        </ca>
        <cert>
        Certificate:
            Data: made up
        \(pem("CERTIFICATE", "N"))
        </cert>
        <key>
        \(pem("PRIVATE KEY", "K"))
        </key>
        """
    static func file(_ remote: String = "remote 192.0.2.1 1194", _ more: String = "", keys: String = keys) -> String {
        "client\ndev tun\nproto udp\n\(remote)\nresolv-retry infinite\nnobind\npersist-key\ncipher AES-256-GCM\nremote-cert-tls server\n\(more)\n\(keys)\n"
    }
    private func read(_ text: String, name: String = "home.ovpn") throws -> Import { try Import.read([(name, Data(text.utf8))]) }
    private func config(_ found: Import, _ place: Int = 0) throws -> String {
        try #require(found.identity(of: found.servers[place])?.openVPN).file(for: found.servers[place], at: "198.51.100.9")
    }

    @Test func aUsualFile() throws {
        let found = try read(Self.file(), name: "Canada - Montreal.ovpn")
        let server = try #require(found.servers.first)
        #expect(found.servers.count == 1 && found.left.isEmpty && found.kind == .openVPN)
        #expect(server.host == "192.0.2.1" && server.port == 1194 && server.city == "ca-mtr" && server.name == "Canada - Montreal")
        let profile = try #require(found.identity(of: server)?.openVPN)
        #expect(!profile.needsLogin && !profile.text.contains("192.0.2.1"))
        let text = try config(found)
        #expect(text.hasSuffix("remote 198.51.100.9 1194 udp\n"))
        for line in ["client", "dev tun", "cipher AES-256-GCM", "remote-cert-tls server", "<ca>", "</key>"] { #expect(text.contains(line + "\n"), "\(line)") }
        // What is for people, and what means nothing here.
        for line in ["made up", "resolv-retry", "persist-key"] { #expect(!text.contains(line), "\(line)") }
    }

    /// Hundreds of files from one provider are hundreds of servers with one secret.
    @Test func manyFilesShareOneSecret() throws {
        let files = (1...200).map { number in
            ("us\(number).ovpn", Data(Self.file("remote 192.0.2.\(number) 1194\nremote 192.0.2.\(number) 443 tcp\nverify-x509-name us\(number).example.com name").utf8))
        }
        let found = try Import.read([("all.zip", Made.zip(files))])
        #expect(found.servers.count == 200 && found.identities.count == 1)
        let server = try #require(found.servers.first { $0.host == "192.0.2.7" })
        let text = try #require(found.identity(of: server)?.openVPN).file(for: server, at: "192.0.2.7")
        #expect(text.hasSuffix("remote 192.0.2.7 1194 udp\nremote 192.0.2.7 443 tcp\nverify-x509-name us7.example.com name\n"))
    }

    @Test func severalServersInOneFile() throws {
        let found = try read(Self.file("remote a.example.com 1194 udp\nremote b.example.com 443 tcp-client\nremote a.example.com 80 tcp4\nremote a.example.com 1194 udp\nremote-random"))
        #expect(Set(found.servers.map(\.host)) == ["a.example.com", "b.example.com"] && found.identities.count == 1)
        #expect(Set(found.servers.map(\.name)) == ["home", "home (2)"])
        let first = try #require(found.servers.first { $0.host == "a.example.com" })
        #expect(first.lines == "remote %address% 1194 udp\nremote %address% 80 tcp")
        let blocks = try read(Self.file("<connection>\nremote a.example.com 1194 udp\n</connection>\n<connection>\nproto tcp\nremote a.example.com 443\n</connection>"))
        #expect(blocks.servers.map(\.lines) == ["remote %address% 1194 udp\nremote %address% 443 tcp"])
    }

    @Test func portAndWayCanStandElsewhere() throws {
        #expect(try read(Self.file("remote a.example.com\nport 443\nproto tcp-client")).servers.map(\.lines) == ["remote %address% 443 tcp"])
        #expect(try read(Self.file("remote a.example.com")).servers.map(\.port) == [1194])
        #expect(try read(Self.file("remote 2001:db8::1 1194 udp6")).servers.map(\.host) == ["2001:db8::1"])
    }

    @Test func aLoginIsAskedFor() throws {
        let noKeys = "<ca>\n\(Self.pem("CERTIFICATE"))\n</ca>"
        for line in ["auth-user-pass", "auth-user-pass login.txt", "auth-user-pass # your account"] {
            let found = try read(Self.file("remote 192.0.2.1", line, keys: noKeys))
            let profile = try #require(found.identities.first?.openVPN)
            #expect(profile.wantsLogin && profile.needsLogin && profile.login == nil)
            #expect(try config(found).contains("\nauth-user-pass\n"))
        }
        let inside = try read(Self.file("remote 192.0.2.1", "<auth-user-pass>\nmade\nup word\n</auth-user-pass>", keys: noKeys))
        #expect(inside.identities.first?.openVPN?.login == .init(user: "made", password: "up word"))
        #expect(inside.identities.first?.openVPN?.needsLogin == false)
        #expect(try !config(inside).contains("up word"))
        let locked = try read(Self.file(keys: Self.keys.replacing("PRIVATE KEY", with: "ENCRYPTED PRIVATE KEY")))
        #expect(locked.identities.first?.openVPN?.needsLogin == true && locked.identities.first?.openVPN?.wantsLogin == false)
    }

    @Test func whatWasTypedStays() throws {
        let text = Self.file("remote 192.0.2.1", "auth-user-pass")
        let (first, other) = (try read(text), try read(Self.file("remote 192.0.2.2", "auth-user-pass\nauth SHA512"), name: "b.ovpn"))
        let typed = first.with(.init(user: "made", password: "up"), forFile: "home.ovpn")
        #expect(first.openVPN(ofFile: "home.ovpn")?.needsLogin == true && typed.openVPN(ofFile: "home.ovpn")?.login?.user == "made" && typed.openVPN(ofFile: "x") == nil)
        #expect(first.with(.init(user: "made", password: "up"), forFile: "x") == first)
        #expect(typed.identities.map { $0.openVPN?.needsLogin } == [false])
        // The same file once more, and one beside it.
        let again = try read(text).added(to: typed)
        #expect(again.servers.count == 1 && again.identities.map { $0.openVPN?.login?.user } == ["made"])
        let both = other.added(to: again)
        #expect(both.servers.count == 2 && Set(both.identities.map { $0.openVPN?.login?.user }) == ["made", nil])
    }

    @Test func keysBesideTheFile() throws {
        let text = Self.file("remote 192.0.2.1", "ca certs/ca.crt\ncert \"my phone.crt\"\nkey phone.key\ntls-auth ta.key 1", keys: "")
        let parts = [
            ("ca.crt", Self.pem("CERTIFICATE")), ("my phone.crt", Self.pem("CERTIFICATE", "N")), ("phone.key", Self.pem("PRIVATE KEY", "K")),
            ("ta.key", "#\n# 2048 bit\n#\n" + Self.pem("OpenVPN Static key V1", "0")),
        ].map { ($0.0, Data($0.1.utf8)) }
        // Chosen together, in any order.
        let together = try Import.read(parts + [("home.ovpn", Data(text.utf8))])
        #expect(together.servers.count == 1 && together.left.isEmpty)
        let config = try config(together)
        #expect(config.contains("key-direction 1\n") && config.contains("<tls-auth>\n-----BEGIN OpenVPN Static key V1-----"))
        #expect(!config.contains("phone.key") && !config.contains("ta.key"))
        // In a folder of a zip.
        let zip = Made.zip(parts.map { ("vpn/" + $0.0, $0.1) } + [("vpn/home.ovpn", Data(text.utf8))])
        #expect(try Import.read([("all.zip", zip)]).servers.count == 1)
        #expect(throws: Import.Problem.unreadable("home.ovpn", .missing)) { try read(text) }
        #expect(throws: Import.Problem.unreadable("ca.crt", .noKey)) { try Import.read([("ca.crt", parts[0].1)]) }
    }

    @Test func whatCannotWorkIsSaid() throws {
        let cases: [(String, ConfReader.Problem)] = [
            (Self.file().replacing("dev tun", with: "dev tap0"), .special), (Self.file("remote 192.0.2.1", "fragment 1300"), .special),
            (Self.file("remote 192.0.2.1", "static-challenge \"Code\" 1\nauth-user-pass"), .special), (Self.file("remote 192.0.2.1", "scramble obfuscate x"), .special),
            (Self.file("remote 192.0.2.1", "socks-proxy 192.0.2.3 1080"), .special), (Self.file("remote 192.0.2.1", "secret static.key"), .special),
            (Self.file("remote 127.0.0.1 1194"), .badServer), (Self.file("remote 192.0.2.1 0"), .badServer), (Self.file("remote here"), .badServer), (Self.file("verb 3"), .noServer),
            (Self.file("remote 192.0.2.1", keys: "<ca>\n\(Self.pem("CERTIFICATE"))\n</ca>"), .noKey), (Self.file(keys: Self.keys.replacing("</key>", with: "")), .notText),
            (Self.file(keys: "<ca>\nhello\n</ca>"), .badKey), (Self.file(keys: Self.keys.replacing("-----END PRIVATE KEY-----", with: "")), .badKey),
            ("server 10.8.0.0 255.255.255.0\nproto udp\ndev tun\n" + Self.keys, .noServer),
        ]
        for (text, problem) in cases { #expect(throws: Import.Problem.unreadable("home.ovpn", problem), "\(text.prefix(200))") { try read(text) } }
        #expect(try read(Self.file("remote 192.0.2.1", "fragment 0")).servers.count == 1)
    }

    /// A file can ask for programs to be run, for files to be written, and for a lot more.
    @Test func nothingStrangeReachesTheLibrary() throws {
        let bad = [
            "up /bin/sh", "down \"/bin/sh -c x\"", "script-security 2", "route-up x", "ipchange x", "tls-verify x", "plugin x.so", "log /tmp/x", "status /tmp/x", "writepid x",
            "management 127.0.0.1 7505", "setenv PATH /x", "iproute x", "user nobody", "chroot /", "daemon", "config other.ovpn", "engine x", "verb 11", "local 192.0.2.77",
        ]
        let text = try config(try read(Self.file("remote 192.0.2.1", bad.joined(separator: "\n"))))
        for line in bad { #expect(!text.contains(line.split(separator: " ")[0] + " ") && !text.contains("\n\(line)\n"), "\(line)") }
        // A word with a line break in it can't smuggle a line in, because there is none in a line.
        #expect(try config(try read(Self.file("remote 192.0.2.1", "verify-x509-name \"C=US, CN=a \\\"b\\\"\" subject"))).hasSuffix("verify-x509-name \"C=US, CN=a \\\"b\\\"\" subject\n"))
    }

    // MARK: What the library is picky about. Each was tried with real servers.

    /// Lines that are in many files, and with which the library doesn't connect.
    @Test func theLibraryOnlyGetsWhatItTakes() throws {
        let bad = [
            "topology subnet", "ping-exit 60", "ncp-disable", "tls-ciphersuites TLS_AES_256_GCM_SHA384", "tls-cipher TLS-DHE-RSA-WITH-AES-256-CBC-SHA",
            "setenv opt tls-cipher \"DEFAULT:@SECLEVEL=0\"", "tls-groups X25519", "compress migrate", "cipher CAMELLIA-256-CBC", "cipher none",
        ]
        let text = try config(try read(Self.file("remote 192.0.2.1", bad.joined(separator: "\n"))))
        for line in bad { #expect(!text.contains(line.split(separator: " ")[0] + " ") || line.hasPrefix("cipher"), "\(line)") }
        #expect(!text.contains("CAMELLIA") && !text.contains("none") && text.contains("cipher AES-256-GCM\n"))
        let others = [
            ("ns-cert-type server", "remote-cert-tls server"), ("tls-version-min 1.3", "tls-version-min 1.2"), ("tls-version-min 1.0 or-highest", "tls-version-min 1.0 or-highest"),
            ("tls-cert-profile insecure", "tls-cert-profile legacy"), ("auth RSA-SHA256", "auth SHA256"), ("auth none", "auth none"), ("compress lz4-v2", "compress lz4-v2"),
            ("Redirect-Gateway def1", "redirect-gateway def1"), ("--redirect-gateway def1 bypass-dhcp", "redirect-gateway def1 bypass-dhcp"),
            ("route 192.0.2.5 255.255.255.0", "route 192.0.2.0 255.255.255.0"), ("route 192.0.2.5 default", "route 192.0.2.5 255.255.255.255"),
            ("route 192.0.2.0 255.255.255.0 net_gateway 5", "route 192.0.2.0 255.255.255.0 net_gateway"), ("route-ipv6 2001:db8::1/32", "route-ipv6 2001:db8::/32"),
        ]
        for (line, wanted) in others { #expect(try config(read(Self.file("remote 192.0.2.1", line))).contains("\n\(wanted)\n"), "\(line)") }
        // Both ways to say how often to ask at once.
        let asks = try config(read(Self.file("remote 192.0.2.1", "keepalive 10 60\nping 15\nping-restart 0\nping-timer-rem")))
        #expect(asks.contains("\nkeepalive 10 60\n") && !asks.contains("\nping"))
        #expect(try config(read(Self.file("remote 192.0.2.1", "ping 15\nping-restart 0"))).contains("\nping 15\nping-restart 0\n"))
    }

    /// The direction can stand behind a block that is in the file.
    @Test func theDirectionOfAKeyInTheFile() throws {
        let block = "<tls-auth>\n\(Self.pem("OpenVPN Static key V1", "0"))\n</tls-auth>"
        #expect(try config(read(Self.file("remote 192.0.2.1", "tls-auth [inline] 1\n\(block)"))).contains("\nkey-direction 1\n"))
        #expect(try config(read(Self.file("remote 192.0.2.1", "tls-auth [inline]\n\(block)"))).contains("key-direction") == false)
    }

    /// The library ignores these, and would trust whoever has a certificate from the same place.
    @Test func aCheckOfTheServerIsNeverLeftOut() {
        let prints = ["peer-fingerprint 00:11", "<peer-fingerprint>\n00:11\n</peer-fingerprint>", "verify-hash 00:11", "x509-username-field emailAddress"]
        for line in prints { #expect(throws: Import.Problem.unreadable("home.ovpn", .special), "\(line)") { try read(Self.file("remote 192.0.2.1", line)) } }
    }

    @Test func anOldCheckOfTheNameStaysWhatItWas() throws {
        // It can also be the beginning of the name, or all of the subject.
        #expect(try config(read(Self.file("remote 192.0.2.1", "tls-remote \"/C=US/CN=a b\""))).hasSuffix("\ntls-remote \"/C=US/CN=a b\"\n"))
    }

    /// Too much for the library is said at once, and not when nobody understands it anymore.
    @Test func whatIsTooLongIsSaid() throws {
        let routes = (0..<3000).map { "route 10.\($0 / 256).\($0 % 256).0 255.255.255.0" }.joined(separator: "\n")
        for more in [routes, "verify-x509-name " + String(repeating: "x", count: 300), "pull-filter ignore " + String(repeating: "x", count: 600)] {
            #expect(throws: Import.Problem.unreadable("home.ovpn", .special)) { try read(Self.file("remote 192.0.2.1", more)) }
        }
        let long = "-----BEGIN CERTIFICATE-----\n\(String(repeating: "M", count: 1300))\n-----END CERTIFICATE-----"
        let text = try config(read(Self.file(keys: Self.keys.replacing(Self.pem("CERTIFICATE"), with: long))))
        #expect(text.split(separator: "\n").allSatisfy { $0.count < 100 } && text.filter { $0 == "M" }.count > 1300)
    }

    /// Long words, quotes and thousands of lines. Each took seconds before, and an iPhone is slower.
    @Test func aStrangeFileTakesNoTime() throws {
        let clock = ContinuousClock()
        let files = [
            "auth-user-pass " + String(repeating: "x", count: 400_000), "verify-x509-name \"" + String(repeating: "x ", count: 200_000), String(repeating: "\\", count: 400_000),
            (0..<40_000).map { "ping \($0)" }.joined(separator: "\n"), String(repeating: "<x>\n</x>\n", count: 40_000), String(repeating: "<x>\n", count: 100_000),
        ]
        for more in files {
            let time = clock.measure { _ = try? read(Self.file("remote 192.0.2.1", more)) }
            #expect(time < .seconds(10), "\(more.prefix(20))")
        }
    }

    /// A certificate beside the file can't say anything else.
    @Test func aPartCantEndItsBlock() {
        let bad = Self.pem("CERTIFICATE").replacing("\n-----END", with: "\n</ca>\nignore-unknown-option </ca> -----END\nmanagement 127.0.0.1 7505\n-----END")
        let text = Self.file("remote 192.0.2.1", "ca ca.crt\nauth-user-pass", keys: "")
        #expect(throws: Import.Problem.unreadable("home.ovpn", .badKey)) { try Import.read([("home.ovpn", Data(text.utf8)), ("ca.crt", Data(bad.utf8))]) }
    }

    /// An accent behind a quote makes one letter of both. The library still sees the quote.
    @Test func aQuoteCantHide() throws {
        let text = try config(read(Self.file("remote 192.0.2.1", "verify-x509-name \"a\\\"\u{301} b\" name")))
        #expect(text.unicodeScalars.split(separator: "\n").last.map { String($0) } == "verify-x509-name \"a\\\"\u{301} b\" name")
    }

    // MARK: Files that belong together

    @Test func keysInOtherFolders() throws {
        let own = { (way: String) in Data(Self.file("remote 192.0.2.1", "ca \(way)ca.crt\nauth-user-pass", keys: "").utf8) }
        let ca = Data(Self.pem("CERTIFICATE").utf8)
        let cases: [(String, String, String)] = [
            ("vpn/Canada/a.ovpn", "../", "vpn/ca.crt"), ("vpn/Canada/a.ovpn", "", "vpn/ca.crt"), ("vpn/a.ovpn", "keys/", "vpn/keys/ca.crt"), ("vpn/a.ovpn", "./keys/", "vpn/keys/ca.crt"),
            ("vpn/conf/a.ovpn", "../keys/", "vpn/keys/ca.crt"), ("vpn/a.ovpn", "/etc/openvpn/", "vpn/ca.crt"), ("vpn/a.ovpn", "\"C:\\\\Program Files\\\\config\\\\\"", "vpn/ca.crt"),
            ("conf/a.ovpn", "", "keys/ca.crt"), ("a.ovpn", "", "CA.crt"),
        ]
        for (file, way, part) in cases {
            let way = way.replacing("\"", with: "")
            let data = way.contains(" ") ? Data(String(decoding: own(way), as: UTF8.self).replacing("ca C:", with: "ca \"C:").replacing("ca.crt", with: "ca.crt\"").utf8) : own(way)
            #expect(try Import.read([("all.zip", Made.zip([(file, data), (part, ca)]))]).servers.count == 1, "\(file) \(way) \(part)")
        }
        // A phone or a mail program adds an end.
        #expect(try Import.read([("all.zip", Made.zip([("a.ovpn", Data(Self.file("remote 192.0.2.1", "ca ca.crt.txt\nauth-user-pass", keys: "").utf8)), ("ca.crt.txt", ca)]))]).servers.count == 1)
    }

    /// Of two with the same name it has to be the right one, and no guess.
    @Test func keysAreNotMixedUp() throws {
        let file = Data(Self.file("remote 192.0.2.1", "ca ca.crt\nauth-user-pass", keys: "").utf8)
        let ca = { (letter: Character) in Data(Self.pem("CERTIFICATE", letter).utf8) }
        let found = try Import.read([
            ("one.zip", Made.zip([("one.ovpn", file), ("ca.crt", ca("A"))])), ("two.zip", Made.zip([("two.ovpn", file), ("ca.crt", ca("B"))])), ("three.ovpn", file), ("ca.crt", ca("C")),
        ])
        for (name, letter) in [("one", "AAAA"), ("two", "BBBB"), ("three", "CCCC")] {
            let server = try #require(found.servers.first { $0.name == name })
            #expect(found.identity(of: server)?.openVPN?.text.contains(letter) == true, "\(name)")
        }
        let doubt = Made.zip([("conf/a.ovpn", file), ("x/ca.crt", ca("A")), ("y/ca.crt", ca("B"))])
        #expect(throws: Import.Problem.unreadable("a.ovpn", .missing)) { try Import.read([("all.zip", doubt)]) }
        let near = Made.zip([("x/a.ovpn", file), ("x/ca.crt", ca("A")), ("ca.crt", ca("B"))])
        #expect(try Import.read([("all.zip", near)]).identities.first?.openVPN?.text.contains("AAAA") == true)
    }

    /// The same name, server and port, once for UDP and once for TCP.
    @Test func bothWaysToOneServerStay() throws {
        let (udp, tcp) = (Self.file("remote 192.0.2.1 443"), Self.file("remote 192.0.2.1 443").replacing("proto udp", with: "proto tcp"))
        let both = try Import.read([("all.zip", Made.zip([("udp/a.ovpn", Data(udp.utf8)), ("tcp/a.ovpn", Data(tcp.utf8))]))])
        #expect(Set(both.servers.map(\.lines)) == ["remote %address% 443 udp", "remote %address% 443 tcp"])
        // Also one after the other, and again.
        let first = try read(udp, name: "a.ovpn")
        let after = try read(tcp, name: "a.ovpn").added(to: first)
        #expect(Set(after.servers.map(\.id)) == Set(both.servers.map(\.id)) && after.servers.count == 2)
        #expect(both.added(to: both).servers.map(\.id) == both.servers.map(\.id))
    }

    /// A new file for one server says nothing about the others.
    @Test func aNewerFileOnlyReplacesItsOwnServer() throws {
        let files = (1...3).map { ("s\($0).ovpn", Data(Self.file("remote 192.0.2.\($0)", "auth-user-pass").utf8)) }
        let old = try Import.read([("all.zip", Made.zip(files))]).with(.init(user: "made", password: "up"), forFile: "all.zip")
        let now = try read(Self.file("remote 192.0.2.2", "auth-user-pass\nauth SHA512"), name: "s2.ovpn").added(to: old)
        #expect(now.servers.map(\.id) == old.servers.map(\.id))
        #expect(now.identity(of: try #require(now.servers.first { $0.name == "s1" }))?.openVPN?.login?.user == "made")
        #expect(now.identity(of: try #require(now.servers.first { $0.name == "s2" }))?.openVPN?.text.contains("SHA512") == true)
    }

    @Test func serversThatCannotBeUsedAreSaid() throws {
        let proxy = "<connection>\nremote 192.0.2.3 443 tcp\nhttp-proxy 192.0.2.4 8080\n</connection>"
        let found = try read(Self.file("remote 192.0.2.1\nremote here 1194\n\(proxy)"))
        #expect(found.servers.map(\.host) == ["192.0.2.1"] && found.left == [Import.Left(.special, count: 2)])
        let many = try read(Self.file((0..<600).map { "remote 198.51.\($0 / 250).\($0 % 250 + 1)" }.joined(separator: "\n") + "\nremote-random"))
        #expect(many.servers.count == 500 && many.left == [Import.Left(.special, count: 100)])
        // Keys for only one of several servers.
        let own = "<connection>\nremote 192.0.2.3\n<tls-auth>\n\(Self.pem("OpenVPN Static key V1", "0"))\n</tls-auth>\n</connection>"
        #expect(throws: Import.Problem.unreadable("home.ovpn", .special)) { try read(Self.file(own)) }
    }

    // MARK: Names

    /// IDs are in the live log.
    @Test func noAddressAndNoUserInAnID() throws {
        let cases: [(String, String, String)] = [
            ("client.ovpn", "remote a.example.com\nremote b.example.com", ""), ("us123.example.com.udp.ovpn", "remote 192.0.2.1", ""),
            ("client.ovpn", "remote 192.0.2.1", "setenv FRIENDLY_NAME \"someone@vpn.example.com/AUTOLOGIN\""), ("someone@vpn.example.com.ovpn", "remote 192.0.2.1", ""),
        ]
        for (name, remote, more) in cases {
            for server in try read(Self.file(remote, more), name: name).servers { #expect(!server.id.contains("example") && !server.id.contains("someone"), "\(server.id)") }
        }
        // Each is called by its own address, if there is nothing else.
        #expect(try Set(read(Self.file(cases[0].1), name: "client.ovpn").servers.map(\.name)) == ["a.example.com", "b.example.com"])
        #expect(try read(Self.file(), name: "home.ovpn").servers.map(\.id) == [PlaceReader.id(name: "home", publicKey: "", host: "192.0.2.1", port: 1194)])
    }

    /// Files are often called like the server, and only have its address inside.
    @Test func placesFromNamesOfFiles() throws {
        let cases = [
            ("us123.udp", "us-xxx"), ("us-123.example.com.udp", "us-xxx"), ("us-ca-102.example.com.tcp443", "us-xca"), ("fr-01.example.com.tcp", "fr-xxx"), ("node-ca-02.example.net.udp", "ca-xxx"),
            ("uk-london.tcp", "gb-lon"), ("de-fra-001.udp1194", "de-fra"), ("Netherlands,_Amsterdam_-_UDP", "nl-ams"), ("TCP.Canada.Montreal", "ca-mtr"), ("mail.example.com", "zz"), ("my.home.vpn", "zz"),
        ]
        for (name, place) in cases {
            let found = try read(Self.file("remote 192.0.2.1"), name: name + ".ovpn").servers.map(\.place)
            #expect(found == [place], "\(name)")
        }
    }

    /// Its networks come from the server. Until then it must not stand in for a VPN for the internet.
    @Test func aWayIntoUnknownNetworksIsNone() throws {
        for lines in ["route-nopull", "pull-filter ignore \"redirect-gateway\""] {
            let identity = try read(Self.file("remote 192.0.2.1", lines)).identities[0]
            #expect(!identity.takesInternet, "\(lines)")
            // Nothing leaks before the answer either.
            #expect(NetworkPlan(settings: TunnelSettings(), identity: identity).included.contains(IPRange("0.0.0.0/0")!))
            #expect(try read(Self.file("remote 192.0.2.1", "redirect-gateway def1\n\(lines)")).identities[0].takesInternet, "\(lines)")
        }
    }

    @Test func aNameWithoutAPasswordIsAsked() throws {
        let found = try read(Self.file("remote 192.0.2.1", "<auth-user-pass>\nmade\n</auth-user-pass>"))
        #expect(found.identities.first?.openVPN?.needsLogin == true)
    }

    @Test(arguments: ["\r\n", "\r", "\n"]) func everyKindOfText(end: String) throws {
        let text = Self.file("  remote 192.0.2.1 1194  \n\t--auth SHA512 # new").replacing("\n", with: end)
        let wide = Data([0xFF, 0xFE]) + text.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
        for data in [Data(text.utf8), Data([0xEF, 0xBB, 0xBF] + text.utf8), wide] {
            let found = try Import.read([("home.txt", data)])
            #expect(try config(found).contains("\nauth SHA512\n") && found.servers.map(\.host) == ["192.0.2.1"])
        }
    }

    @Test func secretsAreNeverWritten() throws {
        let found = try read(Self.file("remote 192.0.2.1", "<auth-user-pass>\nmade\nupword\n</auth-user-pass>"))
        for text in ["\(found)", String(reflecting: found), "\(found.identities)", "\(found.identities[0].openVPN!)", "\(found.identities[0].openVPN!.login!)"] {
            #expect(!text.contains("upword") && !text.contains("KKKK"))
        }
        var dumped = ""
        dump(found, to: &dumped)
        #expect(!dumped.contains("upword") && !dumped.contains("KKKK"))
    }

    @Test func whatIsSavedComesBack() throws {
        let found = try read(Self.file("remote 192.0.2.1", "auth-user-pass")).with(.init(user: "a", password: "b"), forFile: "home.ovpn")
        let payload = Payload(identities: found.identities, servers: found.servers, settings: TunnelSettings(), choice: .smart)
        #expect(try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload)) == payload)
        // Saved before there was any of this.
        let old = #"{"key":"\#(Made.key("p"))","addresses":["10.99.1.2/32"],"dns":[]}"#
        #expect(try JSONDecoder().decode(Identity.self, from: Data(old.utf8)).openVPN == nil)
    }

    // MARK: What the server answers

    private func plan(_ answer: String, _ change: (inout TunnelSettings) -> Void = { _ in }) throws -> NetworkPlan {
        var settings = TunnelSettings()
        change(&settings)
        return NetworkPlan(settings: settings, identity: try read(Self.file()).identities[0].answered(answer))
    }

    /// While nobody has answered yet, everything already goes into the tunnel, and waits there.
    @Test func nothingLeaksBeforeTheAnswer() throws {
        let plan = NetworkPlan(settings: TunnelSettings(), identity: try read(Self.file()).identities[0])
        #expect(plan.included.contains(IPRange("0.0.0.0/0")!) && plan.included.contains(IPRange("::/0")!))
        #expect(plan.addresses.contains { !$0.isIPv6 } && plan.addresses.contains(where: \.isIPv6) && !plan.dns.isEmpty)
    }

    @Test func aWayIntoTheInternet() throws {
        let plan = try plan("address=10.8.0.2/24\ninternet=4\nroute=198.51.100.0/24\ndns=10.8.0.1\nmtu=1500\nexclude=203.0.113.0/24\n")
        #expect(plan.included.contains(IPRange("0.0.0.0/0")!) && plan.dns == ["10.8.0.1"] && plan.inside == "10.8.0.1" && plan.mtu == 1280)
        // The server has no IPv6, so nothing of that may go around it.
        #expect(plan.included.contains(IPRange("::/0")!) && plan.addresses.contains(where: \.isIPv6))
        #expect(plan.excluded.contains(IPRange("203.0.113.0/24")!) && plan.included.contains(IPRange("10.8.0.0/24")!))
        #expect(plan.included.contains(IPRange("10.7.0.1/32")!))
        // Without a DNS of its own there still is one, and not the one around the tunnel.
        #expect(try !self.plan("address=10.8.0.2/24\ninternet=4\n").dns.isEmpty)
    }

    @Test func aWayIntoOneNetwork() throws {
        let plan = try plan("address=10.8.0.2/24\nroute=192.168.50.0/24\ndns=192.168.50.1\n")
        #expect(Set(plan.included) == Set(["10.8.0.0/24", "192.168.50.0/24", "10.7.0.1/32"].compactMap(IPRange.init)) && plan.excluded.isEmpty)
        #expect(plan.dns == ["192.168.50.1"])
    }

    @Test func strangeAnswersDoNoHarm() throws {
        for answer in ["", "address=", "address=x/99\ninternet=4", "dns=10.8.0.1/24\ndns=\nroute=300.1.1.1/8\nmtu=99999", "=\n=\n", "address=0.0.0.0/0"] {
            let identity = try read(Self.file()).identities[0].answered(answer)
            #expect(identity.addresses.isEmpty && identity.dns.isEmpty && identity.mtu == nil, "\(answer)")
            _ = NetworkPlan(settings: TunnelSettings(), identity: identity)
        }
    }

    @Test func wordsInALine() {
        let cases: [(String, [String])] = [
            ("remote a 1", ["remote", "a", "1"]), ("  a\t\"b c\"  'd e' # f", ["a", "b c", "d e"]), ("a \"\" b", ["a", "", "b"]), ("# x", []), ("; x", []), ("a\\ b c#d", ["a b", "c#d"]), ("a \"b", ["a", "b"]),
        ]
        for (line, words) in cases { #expect(OpenVPNReader.words(line[...]) == words, "\(line)") }
    }
}

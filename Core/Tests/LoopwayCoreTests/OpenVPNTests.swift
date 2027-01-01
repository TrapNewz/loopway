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

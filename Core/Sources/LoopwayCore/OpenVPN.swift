import Foundation

/// What an OpenVPN file says, without where its server is. A provider's files mostly differ in
/// nothing else, so hundreds of servers share one of these.
public struct OpenVPN: Hashable, Sendable, Codable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Only for the Keychain and the library that connects: the keys are in here.
    public var text: String
    /// The server wants a user name and a password.
    public var wantsLogin: Bool
    /// The private key in the file is locked with a password.
    public var wantsKeyPassword: Bool
    /// Typed by the user, or from the file.
    public var login: Login?

    public struct Login: Hashable, Sendable, Codable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        public var user: String
        public var password: String
        public var keyPassword: String

        public init(user: String = "", password: String = "", keyPassword: String = "") {
            (self.user, self.password, self.keyPassword) = (user, password, keyPassword)
        }

        public var description: String { "hidden" }
        public var debugDescription: String { "hidden" }
        public var customMirror: Mirror { Mirror(self, children: []) }
    }

    public init(text: String, wantsLogin: Bool = false, wantsKeyPassword: Bool = false, login: Login? = nil) {
        (self.text, self.wantsLogin, self.wantsKeyPassword, self.login) = (text, wantsLogin, wantsKeyPassword, login)
    }

    /// Nobody can connect before the user has typed something.
    public var needsLogin: Bool {
        wantsLogin && (login?.user.isEmpty ?? true) || wantsKeyPassword && (login?.keyPassword.isEmpty ?? true)
    }

    /// The whole file for one server. `address` is where its name was found.
    public func file(for server: Server, at address: String) -> String {
        text + (server.lines ?? "remote \(Self.place) \(server.port) udp").replacing(Self.place, with: address) + "\n"
    }

    /// Stands in `Server.lines` for the address.
    static let place = "%address%"

    public var description: String { "hidden" }
    public var debugDescription: String { "hidden" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

extension Identity {
    /// For an OpenVPN file. Its addresses come from the server, once that has answered.
    public init(openVPN: OpenVPN, allowed: [String]? = nil) {
        self.init(key: Self.mark(openVPN.text), addresses: [], dns: [], allowed: allowed)
        self.openVPN = openVPN
    }

    /// Not a key, but it tells two files apart like one: the same text gives the same.
    private static func mark(_ text: String) -> SecretKey {
        var bytes: [UInt8] = []
        for start in UInt8(1)...4 {
            let sum = ([start] + text.utf8).reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
            bytes += withUnsafeBytes(of: (sum | 1).bigEndian, Array.init)
        }
        return SecretKey(base64: Data(bytes).base64EncodedString())!
    }

    /// With what the server wants the tunnel to be like, a line for each thing. `OpenVPN/openvpn.h`
    /// says which there are.
    public func answered(_ settings: String) -> Identity {
        var new = self
        (new.addresses, new.dns, new.mtu, new.excluded) = ([], [], nil, nil)
        var (networks, left): ([String], [String]) = ([], [])
        for line in settings.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let value = parts[1]
            switch parts[0] {
            case "address": if IPRange(value).map({ !$0.isNobody }) == true { new.addresses.append(value) }
            case "dns": if let range = IPRange(value), !value.contains("/"), !range.isNobody, !new.dns.contains(value) { new.dns.append(value) }
            case "route": if IPRange(value) != nil { networks.append(value) }
            case "exclude": if IPRange(value) != nil { left.append(value) }
            case "internet": networks.append(value == "6" ? "::/0" : "0.0.0.0/0")
            case "mtu": new.mtu = Int(value).flatMap { (576...1500).contains($0) ? $0 : nil }
            default: break
            }
        }
        new.dns = Array(new.dns.prefix(4))
        // The others in the same network are behind the server as well.
        new.allowed = networks + new.addresses
        new.excluded = left.isEmpty ? nil : left
        return new
    }
}

/// Reads one OpenVPN file, whoever made it.
///
/// Only what is known to be harmless is taken over. Nothing in a file is ever run, and what the
/// phone can't do is told instead of ignored.
enum OpenVPNReader {
    struct Result: Equatable {
        var identity: Identity
        var servers: [Server]
        /// How many others stand in the file that can't be used.
        var left = 0
    }

    /// The most servers from one file.
    private static let most = 500

    /// `part` finds another file by what this one calls it, for those that keep their keys beside them.
    static func read(name: String, text: String, part: (String) -> String? = { _ in nil }) throws(ConfReader.Problem) -> Result {
        guard text.utf8.count <= 512 << 10 else { throw .notText }
        let file = try File(text, part)
        guard !file.isSpecial, !file.isTooMuch else { throw .special }
        guard file.blocks["ca"] != nil else { throw .noKey }
        guard (file.blocks["cert"] == nil) == (file.blocks["key"] == nil) else { throw .noKey }
        // Without either, the server couldn't know who it is.
        guard file.blocks["cert"] != nil || file.wantsLogin else { throw .noKey }
        guard !file.remotes.isEmpty else { throw .noServer }

        var hosts: [String] = []
        var lines: [String: [String]] = [:]
        var ports: [String: UInt16] = [:]
        var left = file.proxied
        for remote in file.remotes {
            guard let port = UInt16(remote.port ?? file.port ?? "1194"), port > 0, let host = host(remote.host) else {
                left += 1
                continue
            }
            let line = "remote \(OpenVPN.place) \(port) \(remote.isTCP ?? file.isTCP ? "tcp" : "udp")"
            if lines[host] == nil {
                hosts.append(host)
                ports[host] = port
            }
            if lines[host]?.contains(line) != true, lines[host, default: []].count < 16 { lines[host, default: []].append(line) }
        }
        guard !hosts.isEmpty else { throw .badServer }

        let profile = OpenVPN(text: file.text, wantsLogin: file.wantsLogin, wantsKeyPassword: file.blocks["key"]?.contains("ENCRYPTED") == true, login: file.login)
        // A file that takes nothing from the server names its networks itself.
        let identity = Identity(openVPN: profile, allowed: file.isOnlyOwnRoutes && !file.takesInternet ? file.routes : nil)
        let (title, names) = ConfReader.names(of: name, titles: [file.title].compactMap(\.self), host: hosts[0])
        let hint = hostName(in: name)
        let servers = hosts.prefix(most).enumerated().map { number, host in
            let port = ports[host] ?? 1194
            // Without a name of their own they aren't all called like the first one.
            let called = title == hosts[0] ? host : title
            let lines = lines[host] ?? []
            // One file for UDP and one for TCP often differ in nothing else.
            let isTCP = lines.first?.hasSuffix(" tcp") == true
            let short = called == host ? host : Self.short(called)
            var server = Server(
                id: PlaceReader.id(name: short, publicKey: (short == called ? "" : called) + (isTCP ? " tcp" : ""), host: host, port: port), publicKey: "", host: host,
                port: port, place: PlaceReader.place(in: names, host: IPRange(host) == nil ? host : hint) ?? Server.unknownPlace,
                name: number == 0 || called == host ? called : "\(called) (\(number + 1))")
            server.lines = (lines + [file.check].compactMap(\.self)).joined(separator: "\n")
            return server
        }
        return Result(identity: identity, servers: servers, left: left + max(0, hosts.count - most))
    }

    /// What of a name can be in an ID, because those are in the live log: no user name as in
    /// `someone@vpn.example.com`, and no address as in `us123.example.com.udp`.
    private static func short(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).filter { !$0.contains("@") }.map { $0.prefix { $0 != "." } }.joined(separator: " ")
    }

    /// Many files are called like their server, as in `us-123.example.com.udp.ovpn`, and only have its
    /// address inside. Nothing if this one isn't.
    private static func hostName(in path: String) -> String {
        let last = path.split(separator: "/").last.map { String($0.suffix(300)) } ?? ""
        return ConfReader.host(last.replacing(#/([._-](ovpn|conf|txt|(udp|tcp)[0-9]{0,5}))+$/#.ignoresCase(), with: "")) ?? ""
    }

    /// A phone has no other program that would pass it on.
    private static func host(_ text: String) -> String? {
        if let range = IPRange(text) { return range.isNobody || text.contains("/") ? nil : text }
        return ConfReader.host(text)
    }

    // MARK: The parts of a file

    private struct Remote {
        var host: String
        var port: String?
        var isTCP: Bool?
    }

    private struct File {
        var remotes: [Remote] = []
        var port: String?
        var isTCP = false
        var title: String?
        /// The name the server's certificate has to have. Mostly another one for each server.
        var check: String?
        var blocks: [String: String] = [:]
        var routes: [String] = []
        var wantsLogin = false
        var login: OpenVPN.Login?
        var isSpecial = false
        var isOnlyOwnRoutes = false
        /// It says itself that everything goes through the server.
        var takesInternet = false
        /// How many servers can only be reached through a proxy.
        var proxied = 0
        private var kept: [String] = []
        private var known: Set<String> = []

        private mutating func keep(_ words: [String]) {
            let line = words.map(OpenVPNReader.quoted).joined(separator: " ")
            if known.insert(line).inserted { kept.append(line) }
        }

        /// The library takes 256 KB, counts 64 bytes more for each line and block, and no line over 512.
        /// Later, when connecting, nobody would understand why it doesn't work.
        var isTooMuch: Bool {
            kept.contains { $0.utf8.count > 500 } || (check ?? "").utf8.count > 250 || text.utf8.count + (kept.count + blocks.count) * 128 > 240 << 10
        }

        /// What goes to the library: always in the same order, so that two files that say the same are the same.
        var text: String {
            var lines = ["client", "dev tun", "nobind"] + kept
            // The library doesn't take both.
            if kept.contains(where: { $0.hasPrefix("keepalive ") }) { lines.removeAll { $0.hasPrefix("ping ") || $0.hasPrefix("ping-restart ") } }
            if wantsLogin { lines.append("auth-user-pass") }
            for (name, block) in blocks.sorted(by: { $0.key < $1.key }) { lines += ["<\(name)>", block, "</\(name)>"] }
            return lines.joined(separator: "\n") + "\n"
        }

        init(_ text: String, _ part: (String) -> String?) throws(ConfReader.Problem) {
            var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)[...]
            while let line = lines.popFirst() {
                let words = OpenVPNReader.words(line)
                guard let first = words.first else { continue }
                if first.hasPrefix("<"), first.hasSuffix(">"), !first.hasPrefix("</") {
                    let name = first.dropFirst().dropLast().lowercased()
                    guard let end = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "</\(name)>" }) else { throw .notText }
                    let inside = lines[..<end].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    lines = lines[(end + 1)...]
                    try read(block: name, inside)
                } else {
                    try read(words, part)
                }
            }
        }

        private mutating func read(block name: String, _ lines: [String]) throws(ConfReader.Problem) {
            switch name {
            case "connection":
                var one = Remote(host: "")
                for line in lines {
                    let words = OpenVPNReader.words(line[...])
                    switch (words.first?.lowercased(), words.count) {
                    case ("remote", 2...): one = Self.remote(words, before: one)
                    case ("proto", 2...): one.isTCP = one.isTCP ?? Self.isTCP(words[1])
                    case ("port", 2...), ("rport", 2...): one.port = one.port ?? words[1]
                    case ("http-proxy", _), ("socks-proxy", _):
                        proxied += 1
                        return
                    case ("fragment", 2...) where words[1] != "0": isSpecial = true
                    // A key for this one server alone.
                    case ("tls-auth", _), ("tls-crypt", _), ("tls-crypt-v2", _), ("<tls-auth>", _), ("<tls-crypt>", _), ("<tls-crypt-v2>", _): isSpecial = true
                    default: break
                    }
                }
                if !one.host.isEmpty { remotes.append(one) }
            case "auth-user-pass":
                wantsLogin = true
                // A name alone still leaves something to ask.
                if lines.count > 1 { login = OpenVPN.Login(user: lines[0], password: lines[1]) }
            case "ca", "cert", "key", "extra-certs", "tls-auth", "tls-crypt", "tls-crypt-v2", "crl-verify":
                // What stands around the keys is for people, and can be anything.
                var (inside, isIn) = ([String](), false)
                for line in lines {
                    if line.hasPrefix("-----BEGIN ") { isIn = true }
                    if isIn { inside.append(line) }
                    if line.hasPrefix("-----END ") { isIn = false }
                }
                // A file beside this one could end the block in the middle, and say what it likes behind it.
                guard !inside.isEmpty, !isIn, !inside.contains(where: { $0.contains("<") }) else { throw .badKey }
                // Some write a whole key into one line, which is too long for the library.
                blocks[name] = inside.flatMap { $0.utf8.count > 500 ? Self.pieces(of: $0) : [$0] }.joined(separator: "\n")
            // With Mbed TLS the library doesn't look at a fingerprint, and would trust anyone.
            case "pkcs12", "secret", "http-proxy-user-pass", "peer-fingerprint": isSpecial = true
            default: break
            }
        }

        private mutating func read(_ all: [String], _ part: (String) -> String?) throws(ConfReader.Problem) {
            var words = all
            // `setenv opt …` means that it may be left out by those who don't know it.
            if words.count > 2, words[0].lowercased() == "setenv", words[1].lowercased() == "opt" { words.removeFirst(2) }
            var key = words[0].lowercased()
            if key.hasPrefix("--") { key.removeFirst(2) }
            let value = words.count > 1 ? words[1] : nil
            switch key {
            case "remote": if value != nil { remotes.append(Self.remote(words)) }
            case "port", "rport": port = value
            case "proto": isTCP = value.map(Self.isTCP) ?? false
            case "dev", "dev-type": if value?.lowercased().hasPrefix("tap") == true { isSpecial = true }
            case "auth-user-pass": wantsLogin = true
            case "setenv":
                // Some say here what people should call it.
                if words.count > 2, ["FRIENDLY_NAME", "PROFILE_NAME"].contains(words[1]) { title = words[2...].joined(separator: " ") }
            case "verify-x509-name", "tls-remote":
                guard let value else { break }
                check = ([key, value] + (key == "tls-remote" ? [] : words.dropFirst(2).prefix(1))).map(OpenVPNReader.quoted).joined(separator: " ")
            case "ca", "cert", "key", "extra-certs", "tls-auth", "tls-crypt", "tls-crypt-v2", "crl-verify":
                if key == "tls-auth", words.count > 2, ["0", "1"].contains(words[2]) { keep(["key-direction", words[2]]) }
                // Inside the file is better than beside it.
                guard let value, value != "[inline]", blocks[key] == nil else { break }
                guard let text = part(value) else { throw .missing }
                try read(block: key, text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
            case "route", "route-ipv6":
                guard let value else { break }
                let isFour = key == "route"
                let text = isFour ? "\(value)/\(Self.length(ofMask: words.count > 2 ? words[2] : "255.255.255.255") ?? 32)" : value
                // The library wants the first address of the network.
                guard let network = IPRange(text).flatMap({ IPRange.merged([$0]).first }), network.isIPv6 != isFour else { break }
                let line = isFour ? [key, network.address, network.mask] : [key, "\(network.address)/\(network.length)"]
                // `net_gateway` keeps it out of the tunnel. How far it is can stand behind that.
                if words.dropFirst(isFour ? 3 : 2).first?.hasPrefix("net_gateway") == true { keep(line + ["net_gateway"]) } else {
                    routes.append("\(network.address)/\(network.length)")
                    keep(line)
                }
            case "route-nopull":
                isOnlyOwnRoutes = true
                keep([key])
            case "pull-filter":
                guard words.count > 2 else { break }
                if value == "ignore" || value == "reject", "redirect-gateway".hasPrefix(words[2]) || words[2].hasPrefix("redirect-gateway") { isOnlyOwnRoutes = true }
                keep([key, words[1], words[2...].joined(separator: " ")])
            case "redirect-gateway":
                takesInternet = true
                keep([key] + words.dropFirst())
            case "fragment": if value != "0" { isSpecial = true }
            // What the library here can't do, or what hides the connection in a way that only a
            // changed server understands.
            case "secret", "pkcs12", "static-challenge", "scramble", "http-proxy", "socks-proxy", "cryptoapicert", "pkcs11-id", "pkcs11-providers", "management-external-key", "obfs",
                // Ways to know the server that the library doesn't have. Without them it could be anyone.
                "peer-fingerprint", "verify-hash", "x509-username-field":
                isSpecial = true
            // That is the other side.
            case "server", "server-bridge", "tls-server": throw .noServer
            // Nearly every server agrees on a newer one anyway.
            case "cipher": if let value, Self.ciphers.contains(value.uppercased()) { keep([key, value]) }
            // That can't be agreed on.
            case "auth":
                guard let value = value?.uppercased().replacing("RSA-", with: "") else { break }
                if Self.digests.contains(value) { keep([key, value == "NONE" ? "none" : value]) } else { isSpecial = true }
            // Mbed TLS doesn't know the old mark in a certificate. The newer one says the same, and the
            // programs that made the old one made both.
            case "ns-cert-type": if let value { keep(["remote-cert-tls", value]) }
            // The library calls the least that it may be, and knows nothing above 1.2. It takes 1.3 if the server has it.
            case "tls-version-min": keep([key] + (value == "1.3" ? ["1.2"] : words.dropFirst().prefix(2)))
            // The library has no less careful one.
            case "tls-cert-profile": if let value { keep([key, value == "insecure" ? "legacy" : value]) }
            // For a server that is about to give it up.
            case "compress": if value != "migrate" { keep([key] + words.dropFirst()) }
            case _ where Self.harmless.contains(key): keep([key] + words.dropFirst())
            default: break
            }
        }

        /// How it is encrypted, when it asks whether someone is still there, and what goes through it.
        ///
        /// Not in here although many files have them: `topology`, `ping-exit`, `ncp-disable` and
        /// `tls-ciphersuites`, because the library ends with an error if a file says that. And `tls-cipher` and
        /// `tls-groups`: the library takes those for TLS 1.3 as well, or knows none of the names, and then
        /// nothing is left that the server could choose from. Mbed TLS has only good ones to begin with.
        private static let harmless: Set<String> = [
            "data-ciphers", "data-ciphers-fallback", "ncp-ciphers", "key-direction", "comp-lzo", "allow-compression",
            "remote-cert-tls", "remote-cert-ku", "remote-cert-eku", "tls-version-max", "reneg-sec", "reneg-bytes", "reneg-pkts", "tun-mtu", "mssfix",
            "ping", "ping-restart", "keepalive", "hand-window", "tran-window", "server-poll-timeout", "connect-timeout", "explicit-exit-notify",
            "dhcp-option", "dns", "redirect-private", "block-ipv6", "push-peer-info", "auth-retry", "tls-timeout",
        ]
        /// Those the library has a name for.
        private static let ciphers: Set<String> = [
            "AES-128-CBC", "AES-192-CBC", "AES-256-CBC", "AES-128-GCM", "AES-192-GCM", "AES-256-GCM", "CHACHA20-POLY1305", "DES-CBC", "DES-EDE3-CBC", "BF-CBC",
        ]
        private static let digests: Set<String> = ["NONE", "MD5", "SHA1", "SHA224", "SHA256", "SHA384", "SHA512"]

        private static func pieces(of line: String) -> [String] {
            let letters = Array(line.utf8)
            return stride(from: 0, to: letters.count, by: 64).map { String(decoding: letters[$0..<min($0 + 64, letters.count)], as: UTF8.self) }
        }

        private static func remote(_ words: [String], before: Remote = Remote(host: "")) -> Remote {
            Remote(host: words[1], port: words.count > 2 ? words[2] : before.port, isTCP: words.count > 3 ? isTCP(words[3]) : before.isTCP)
        }

        private static func isTCP(_ word: String) -> Bool { word.lowercased().hasPrefix("tcp") }

        /// 24 for `255.255.255.0`, or nothing if it has holes.
        private static func length(ofMask text: String) -> Int? { (0...32).first { IPRange("0.0.0.0/\($0)")?.mask == text } }
    }

    /// The words of a line, without a remark at its end. A word can stand in quotes.
    static func words(_ line: Substring) -> [String] {
        var (words, word): ([String], String.UnicodeScalarView?) = ([], nil)
        var (quote, isNext): (Unicode.Scalar?, Bool) = (nil, false)
        // In place: a word can be as long as the file.
        func add(_ letter: Unicode.Scalar) {
            if word == nil { word = .init() }
            word?.append(letter)
        }
        // By scalars, like the library: an accent behind a quote would hide it.
        for letter in line.unicodeScalars {
            if isNext {
                add(letter)
                isNext = false
            } else if letter == "\\", quote != "'" {
                isNext = true
            } else if let open = quote {
                if letter == open { quote = nil } else { add(letter) }
            } else if letter == "\"" || letter == "'" {
                (quote, word) = (letter, word ?? .init())
            } else if letter.properties.isWhitespace {
                if let done = word { words.append(String(done)) }
                word = nil
            } else if (letter == "#" || letter == ";") && word == nil {
                break
            } else {
                add(letter)
            }
        }
        if let done = word { words.append(String(done)) }
        return words
    }

    private static func quoted(_ word: String) -> String {
        let scalars = word.unicodeScalars
        guard word.isEmpty || scalars.contains(where: { $0.properties.isWhitespace || "\"'\\#;".unicodeScalars.contains($0) }) else { return word }
        var text = String.UnicodeScalarView("\"".unicodeScalars)
        for letter in scalars {
            if letter == "\"" || letter == "\\" { text.append("\\") }
            text.append(letter)
        }
        text.append("\"")
        return String(text)
    }
}

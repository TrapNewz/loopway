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
    }

    /// `part` finds another file by its name, for those that keep their keys beside them.
    static func read(name: String, text: String, part: (String) -> String? = { _ in nil }) throws(ConfReader.Problem) -> Result {
        guard text.utf8.count <= 512 << 10 else { throw .notText }
        let file = try File(text, part)
        guard !file.isSpecial else { throw .special }
        guard file.blocks["ca"] != nil || file.hasFingerprint else { throw .noKey }
        guard (file.blocks["cert"] == nil) == (file.blocks["key"] == nil) else { throw .noKey }
        // Without either, the server couldn't know who it is.
        guard file.blocks["cert"] != nil || file.wantsLogin else { throw .noKey }
        guard !file.remotes.isEmpty else { throw .noServer }

        var hosts: [String] = []
        var lines: [String: [String]] = [:]
        var ports: [String: UInt16] = [:]
        for remote in file.remotes {
            guard let port = UInt16(remote.port ?? file.port ?? "1194"), port > 0, let host = host(remote.host) else { continue }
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
        let identity = Identity(openVPN: profile, allowed: file.isOnlyOwnRoutes ? file.routes : nil)
        let (title, names) = ConfReader.names(of: name, titles: [file.title].compactMap(\.self), host: hosts[0])
        let servers = hosts.prefix(64).enumerated().map { number, host in
            let port = ports[host] ?? 1194
            var server = Server(
                id: PlaceReader.id(name: title, publicKey: "", host: host, port: port), publicKey: "", host: host, port: port,
                place: PlaceReader.place(in: names, host: host) ?? Server.unknownPlace, name: number == 0 ? title : "\(title) (\(number + 1))")
            server.lines = ((lines[host] ?? []) + [file.check].compactMap(\.self)).joined(separator: "\n")
            return server
        }
        return Result(identity: identity, servers: servers)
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
        var hasFingerprint = false
        private var kept: [String] = []

        /// What goes to the library: always in the same order, so that two files that say the same are the same.
        var text: String {
            var lines = ["client", "dev tun", "nobind"] + kept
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
                    case ("http-proxy", _), ("socks-proxy", _): return
                    case ("fragment", 2...) where words[1] != "0": isSpecial = true
                    default: break
                    }
                }
                if !one.host.isEmpty { remotes.append(one) }
            case "auth-user-pass":
                wantsLogin = true
                if let user = lines.first { login = OpenVPN.Login(user: user, password: lines.dropFirst().first ?? "") }
            case "ca", "cert", "key", "extra-certs", "tls-auth", "tls-crypt", "tls-crypt-v2", "crl-verify":
                // What stands around the keys is for people, and can be anything.
                var (inside, isIn) = ([String](), false)
                for line in lines {
                    if line.hasPrefix("-----BEGIN ") { isIn = true }
                    if isIn { inside.append(line) }
                    if line.hasPrefix("-----END ") { isIn = false }
                }
                guard !inside.isEmpty, !isIn else { throw .badKey }
                blocks[name] = inside.joined(separator: "\n")
            case "peer-fingerprint":
                hasFingerprint = true
                blocks[name] = lines.joined(separator: "\n")
            case "pkcs12", "secret", "http-proxy-user-pass": isSpecial = true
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
                check = (["verify-x509-name", value] + (key == "tls-remote" ? ["name"] : Array(words.dropFirst(2).prefix(1)))).map(OpenVPNReader.quoted).joined(separator: " ")
            case "ca", "cert", "key", "extra-certs", "tls-auth", "tls-crypt", "tls-crypt-v2", "crl-verify":
                guard let value, value != "[inline]" else { break }
                if key == "tls-auth", words.count > 2, ["0", "1"].contains(words[2]) { kept.append("key-direction \(words[2])") }
                // Inside the file is better than beside it.
                guard blocks[key] == nil else { break }
                let name = value.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? value
                guard let text = part(name) else { throw .missing }
                try read(block: key, text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
            case "route", "route-ipv6":
                guard let value else { break }
                let network = key == "route" ? "\(value)/\(Self.length(ofMask: words.count > 2 ? words[2] : "255.255.255.255") ?? 32)" : value
                guard IPRange(network) != nil else { break }
                // `net_gateway` keeps it out of the tunnel.
                if words.last == "net_gateway" || words.last == "net_gateway_ipv6" { kept.append(words.joined(separator: " ")) } else {
                    routes.append(network)
                    kept.append("\(key) \(words.dropFirst().prefix(key == "route" ? 2 : 1).joined(separator: " "))")
                }
            case "route-nopull": (isOnlyOwnRoutes, kept) = (true, kept + ["route-nopull"])
            case "pull-filter":
                if words.count > 2, value == "ignore" || value == "reject", "redirect-gateway".hasPrefix(words[2]) || words[2].hasPrefix("redirect-gateway") { isOnlyOwnRoutes = true }
                if words.count > 2 { kept.append((["pull-filter", words[1]] + [words[2...].joined(separator: " ")]).map(OpenVPNReader.quoted).joined(separator: " ")) }
            case "redirect-gateway": (isOnlyOwnRoutes, kept) = (false, kept + [words.joined(separator: " ")])
            case "peer-fingerprint": if value != nil { (hasFingerprint, kept) = (true, kept + [words.joined(separator: " ")]) }
            case "fragment": if value != "0" { isSpecial = true }
            // What the library here can't do, or what hides the connection in a way that only a
            // changed server understands.
            case "secret", "pkcs12", "static-challenge", "scramble", "http-proxy", "socks-proxy", "cryptoapicert", "pkcs11-id", "pkcs11-providers", "management-external-key", "obfs":
                isSpecial = true
            // That is the other side.
            case "server", "server-bridge": throw .noServer
            case _ where Self.harmless.contains(key):
                let line = ([key] + words.dropFirst().map(OpenVPNReader.quoted)).joined(separator: " ")
                if !kept.contains(line) { kept.append(line) }
            default: break
            }
        }

        /// How it is encrypted, when it asks whether someone is still there, and what goes through it.
        private static let harmless: Set<String> = [
            "auth", "cipher", "data-ciphers", "data-ciphers-fallback", "ncp-ciphers", "ncp-disable", "key-direction", "compress", "comp-lzo", "allow-compression",
            "remote-cert-tls", "remote-cert-ku", "remote-cert-eku", "ns-cert-type", "tls-version-min", "tls-version-max", "tls-cipher", "tls-ciphersuites",
            "tls-groups", "tls-cert-profile", "reneg-sec", "reneg-bytes", "reneg-pkts", "tun-mtu", "mssfix", "ping", "ping-restart", "ping-exit", "keepalive",
            "hand-window", "tran-window", "server-poll-timeout", "connect-timeout", "explicit-exit-notify", "dhcp-option", "dns", "redirect-private", "topology",
            "block-ipv6", "push-peer-info", "auth-retry", "tls-timeout",
        ]

        private static func remote(_ words: [String], before: Remote = Remote(host: "")) -> Remote {
            Remote(host: words[1], port: words.count > 2 ? words[2] : before.port, isTCP: words.count > 3 ? isTCP(words[3]) : before.isTCP)
        }

        private static func isTCP(_ word: String) -> Bool { word.lowercased().hasPrefix("tcp") }

        /// 24 for `255.255.255.0`, or nothing if it has holes.
        private static func length(ofMask text: String) -> Int? { (0...32).first { IPRange("0.0.0.0/\($0)")?.mask == text } }
    }

    /// The words of a line, without a remark at its end. A word can stand in quotes.
    static func words(_ line: Substring) -> [String] {
        var (words, word): ([String], String?) = ([], nil)
        var (quote, isNext): (Character?, Bool) = (nil, false)
        for letter in line {
            if isNext {
                (word, isNext) = ((word ?? "") + String(letter), false)
            } else if letter == "\\", quote != "'" {
                isNext = true
            } else if let open = quote {
                if letter == open { quote = nil } else { word = (word ?? "") + String(letter) }
            } else if letter == "\"" || letter == "'" {
                (quote, word) = (letter, word ?? "")
            } else if letter.isWhitespace {
                if let done = word { words.append(done) }
                word = nil
            } else if (letter == "#" || letter == ";") && word == nil {
                break
            } else {
                word = (word ?? "") + String(letter)
            }
        }
        if let done = word { words.append(done) }
        return words
    }

    private static func quoted(_ word: String) -> String {
        guard word.isEmpty || word.contains(where: { $0.isWhitespace || "\"'\\#;".contains($0) }) else { return word }
        return "\"\(word.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))\""
    }
}

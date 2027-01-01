import Foundation

/// What a file is, by what is in it. Names lie: a phone adds `.txt`, a browser `(1)`, and a mail
/// program takes the end away.
enum FileKind: Equatable {
    case wireGuard, configuration, openVPN
    /// A list of links like `vless://…`, plain or packed as Base64 the way subscriptions are. How
    /// many there are of each kind, by the word in front.
    case links([String: Int])
    /// A certificate or a key that another file needs.
    case part
    case unknown

    /// The text of a file without the marks some programs put in front, or nothing if it isn't text.
    /// One strange letter in a remark is no reason to refuse it. Pictures and the like have zeros.
    static func text(of data: Data) -> String? {
        let isWide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard var text = isWide ? String(data: data, encoding: .utf16) : String(decoding: data, as: UTF8.self), !text.utf8.contains(0) else { return nil }
        if text.unicodeScalars.first == "\u{FEFF}" { text.unicodeScalars.removeFirst() }
        return text
    }

    /// The first line that only one of them can have decides.
    static func of(_ text: String) -> FileKind {
        var openVPN: Set<String> = []
        for line in text.utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            let line = line.drop { $0 == 0x20 || $0 == 0x09 }
            guard let first = line.first, first != UInt8(ascii: "#"), first != UInt8(ascii: ";") else { continue }
            // No word that is looked for is longer.
            let start = String(decoding: line.prefix(40), as: UTF8.self).lowercased()
            if start.hasPrefix("[interface]") || start.hasPrefix("[peer]") { return .wireGuard }
            if isConfiguration(start) { return .configuration }
            if let word = start.split(whereSeparator: \.isWhitespace).first, openVPNWords.contains(String(word)) {
                openVPN.insert(String(word))
                // One word alone could stand in any text.
                if openVPN.count > 1, !openVPN.isDisjoint(with: ["client", "remote", "<ca>", "<connection>"]) { return .openVPN }
            }
        }
        // All in one line, as programs write it.
        if text.utf8.first(where: { $0 > 0x20 }) == UInt8(ascii: "{"), text.contains(#""proxies""#) { return .configuration }
        if openVPN.isEmpty, text.contains("-----BEGIN "), text.contains("-----END ") { return .part }
        let links = links(in: text)
        if !links.isEmpty { return .links(links) }
        return unpacked(text).map(Self.links).flatMap { $0.isEmpty ? nil : .links($0) } ?? .unknown
    }

    private static let configurationKeys: Set<Substring> = [
        "proxies", "proxy", "proxy-providers", "proxy-groups", "proxy group", "rules", "rule", "rule-providers", "sub-rules", "payload",
        "mixed-port", "socks-port", "redir-port", "tproxy-port", "allow-lan", "external-controller",
    ]
    private static let openVPNWords: Set<String> = [
        "client", "remote", "dev", "proto", "nobind", "persist-key", "persist-tun", "auth-user-pass", "remote-cert-tls", "resolv-retry", "tls-client",
        "remote-random", "tls-auth", "tls-crypt", "comp-lzo", "cipher", "data-ciphers", "auth", "verb", "ca", "cert", "key", "<ca>", "<cert>", "<key>", "<tls-auth>", "<tls-crypt>", "<connection>",
    ]

    /// `proxies:`, also with quotes around it.
    private static func isConfiguration(_ start: String) -> Bool {
        guard let colon = start.firstIndex(of: ":") else { return false }
        let rest = start[start.index(after: colon)...]
        let key = start[..<colon].trimmingCharacters(in: ["\"", "'", " ", "\t", "{"])
        return (rest.isEmpty || rest.first?.isWhitespace == true || start.contains("\"")) && configurationKeys.contains(key[...])
    }

    /// How many lines are a link, by the word in front. Nothing if the first line isn't one.
    private static func links(in text: String) -> [String: Int] {
        var found: [String: Int] = [:]
        for line in text.utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            // By bytes: a subscription can have a hundred thousand lines.
            let start = line.drop { $0 == 0x20 || $0 == 0x09 }.prefix(32)
            guard let first = start.first, first != UInt8(ascii: "#") else { continue }
            let word = start.prefix { isLetter($0) || (0x30...0x39).contains($0) || "+.-".utf8.contains($0) }
            if isLetter(first), start.dropFirst(word.count).starts(with: "://".utf8) {
                found[String(decoding: word, as: UTF8.self).lowercased(), default: 0] += 1
            } else if found.isEmpty {
                return [:]
            }
        }
        return found
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) }

    /// The text inside Base64, if the whole file is that.
    private static func unpacked(_ text: String) -> String? {
        var clean: [UInt8] = []
        for byte in text.utf8 where byte > 0x20 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, UInt8(ascii: "+"), UInt8(ascii: "/"): clean.append(byte)
            // Another way to write the same two signs.
            case UInt8(ascii: "-"): clean.append(UInt8(ascii: "+"))
            case UInt8(ascii: "_"): clean.append(UInt8(ascii: "/"))
            case UInt8(ascii: "="): break
            default: return nil
            }
        }
        guard clean.count >= 16 else { return nil }
        clean.append(contentsOf: repeatElement(UInt8(ascii: "="), count: (4 - clean.count % 4) % 4))
        return Data(base64Encoded: Data(clean)).flatMap { Self.text(of: $0) }
    }
}

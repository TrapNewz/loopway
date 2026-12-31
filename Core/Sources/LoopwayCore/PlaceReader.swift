import Foundation

/// Finds out where a server is from what it is called. Providers write that in many ways, and
/// people call their own servers what they like. A wrong place is worse than none, so a word that
/// could be something else only counts together with something that fits it.
public enum PlaceReader {
    /// `ca-mtr`, `ca-xxx` if only the country can be told, or nothing.
    public static func place(in name: String, host: String = "") -> String? { place(in: [name], host: host) }

    /// The same for a server with several names. The first one that says something counts, the
    /// others and the host only add what it leaves open.
    static func place(in names: [String], host: String = "") -> String? {
        if let first = names.first, let id = ConfReader.serverName(in: first) {
            let city = String(id.prefix(6))
            if Places.place(city) != nil { return city }
            if Places.country(String(id.prefix(2))) != nil { return only(String(id.prefix(2))) }
        }
        let texts = names.map { Clues(name: $0) }
        let address = Clues(host: host)
        let all = texts + [address]
        let country: String
        switch all.lazy.map({ $0.country }).first(where: { $0 != .none }) ?? .none {
        case .one(let one): country = one
        case .several(let several):
            // `San Jose` is in two countries. Something else may say which.
            let others = Set(all.flatMap(\.countries)).intersection(several)
            guard others.count == 1, let one = others.first else { return nil }
            country = one
        case .contradiction: return nil
        case .none:
            // Two halves of a clue, like `Dallas` and `dfw-101`, make a whole one.
            let both = texts.reduce(Set()) { $0.union($1.maybe) }.intersection(address.maybe)
            guard both.count == 1 else { return nil }
            return both.first
        }
        for one in all {
            let here = one.cities.union(one.maybe).filter { $0.hasPrefix(country + "-") }
            // `US-CA Los Angeles`: the city says more than the state.
            let cities = here.filter { !Places.isState($0) }
            let best = cities.isEmpty ? here : cities
            if best.count == 1, let city = best.first { return city }
            if !best.isEmpty { break }
        }
        return only(country)
    }

    /// Only the country, or its one city if it is hardly more than that, like Singapore.
    private static func only(_ country: String) -> String { Places.wholeCountry(country) ?? "\(country)-\(Server.unknownCity)" }

    /// For a server without a name like `ca-mtr-wg-301`: the same for the same server every time,
    /// so that choices and favourites survive another import.
    ///
    /// The end is made from all of it. So two servers with the same name differ, and none is ever
    /// called like one of those, because they end with four digits at most. The address isn't in it,
    /// also if the server has no other name: IDs are in the live log, and people share that.
    public static func id(name: String, publicKey: String, host: String, port: UInt16) -> String {
        let name = plain(name)
        let clean = name.replacing(plain(host), with: "-").map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        let short = String(clean).split(separator: "-").joined(separator: "-").prefix(40)
        // FNV-1a, because Swift's own hash is another one at every start.
        let sum = "\(name)\n\(publicKey)\n\(host.lowercased())\n\(port)".utf8
            .reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        let hex = String(sum >> 32 ^ sum & 0xFFFF_FFFF, radix: 16)
        let end = String(repeating: "0", count: 8 - hex.count) + hex
        return short.isEmpty ? "server-\(end)" : "\(short)-\(end)"
    }

    /// Whether a name says no more than `wg0` or `server 1`.
    static func isEmpty(_ name: String) -> Bool { Clues.isEmpty(name) }

    /// Lower case, without accents, and one kind of letter for those that look alike.
    static func plain(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacing("ø", with: "o").replacing("ł", with: "l").replacing("đ", with: "d").replacing("ı", with: "i")
            .replacing("ß", with: "ss").precomposedStringWithCanonicalMapping
    }
}

/// What a name says about a place, and how sure that is.
private struct Clues {
    enum Country: Equatable { case none, one(String), several(Set<String>), contradiction }

    /// Sure ones.
    var cities: Set<String> = []
    /// Words that are something else as well. They count if something sure fits them.
    var maybe: Set<String> = []
    /// Said in full, by a flag, or by a code. What comes first is the most reliable.
    private var said: Set<String> = []
    private var flags: Set<String> = []
    private var codes: Set<String> = []
    /// `US - London` can't be right.
    private var isContradiction = false
    /// A part of the host says that it is one of a VPN.
    private var isServer = false

    var countries: Set<String> { [said, flags, codes].first { !$0.isEmpty } ?? [] }

    var country: Country {
        let sure = countries
        if sure.count > 1 || isContradiction { return .contradiction }
        if let one = sure.first { return .one(one) }
        let around = Set(cities.map { String($0.prefix(2)) })
        if around.count > 1 { return .several(around) }
        return around.first.map(Country.one) ?? .none
    }

    init(name: String) { read(String(name.prefix(200)), isHost: false) }

    /// The end of a host is the provider's, or whoever's. `.de` doesn't say where a server is.
    init(host: String) {
        guard IPRange(host) == nil else { return }
        let labels = host.prefix(253).split(separator: ".").dropLast(2).prefix(4).map(String.init)
        // `mx1` alone gets mail. `mx1.wg` is a server in Mexico.
        isServer = labels.contains { Lexicon.servers.contains(PlaceReader.plain($0)) }
        for label in labels { read(label, isHost: true) }
    }

    // MARK: Words

    private struct Word {
        var text: String
        var isUpper: Bool
        /// What stands between it and the word before.
        var gap: String
        var isNumber: Bool { text.first?.isNumber == true }
        /// Says nothing about a place, and nothing against one either.
        var isNeutral: Bool { isNumber || Lexicon.neutral.contains(text) }
    }

    /// `nl1-wg` is `nl`, `1`, `wg`.
    private static func words(_ text: String) -> [Word] {
        var (words, gap, word) = ([Word](), "", "")
        func finish() {
            if !word.isEmpty {
                words.append(Word(text: PlaceReader.plain(word), isUpper: word == word.uppercased(), gap: gap))
                (word, gap) = ("", "")
            }
        }
        for character in text {
            let (isLetter, isNumber) = (character.isLetter, character.isNumber)
            if let last = word.last, last.isNumber != isNumber || !isLetter && !isNumber { finish() }
            if isLetter || isNumber { word.append(character) } else { gap.append(character) }
        }
        finish()
        return Array(words.prefix(40))
    }

    static func isEmpty(_ name: String) -> Bool { words(name).allSatisfy { $0.isNeutral || Lexicon.empty.contains($0.text) } }

    private mutating func read(_ text: String, isHost: Bool) {
        readFlags(text)
        for (word, country) in Lexicon.unspaced where text.contains(word) { said.insert(country) }
        let words = Self.words(text)
        let named = readNames(words)
        readCodes(words, named, isHost)
    }

    /// Two letters of a kind of their own make a flag.
    private mutating func readFlags(_ text: String) {
        for character in text {
            let letters = character.unicodeScalars.compactMap { scalar in
                (0x1F1E6...0x1F1FF).contains(scalar.value) ? UnicodeScalar(scalar.value - 0x1F1E6 + 97) : nil
            }
            guard letters.count == 2 else { continue }
            let code = String(String.UnicodeScalarView(letters))
            if Places.country(code) != nil { flags.insert(code) }
        }
    }

    /// Names of cities, states and countries, the longest first: `New Jersey` isn't Jersey.
    /// Answers what was found at which word.
    private mutating func readNames(_ words: [Word]) -> [Int: (end: Int, places: Set<String>)] {
        var found: [Int: (end: Int, places: Set<String>)] = [:]
        var start = 0
        while start < words.count {
            var length = min(Lexicon.longest, words.count - start)
            while length > 0 {
                let name = words[start..<start + length].map(\.text).joined(separator: " ")
                if let entry = Lexicon.names[name] {
                    said.formUnion(entry.countries)
                    cities.formUnion(entry.cities)
                    maybe.formUnion(entry.maybe)
                    found[start] = (start + length, entry.cities.union(entry.maybe))
                    break
                }
                length -= 1
            }
            start += max(1, length)
        }
        return found
    }

    // MARK: Codes

    /// `us-lax`, `US-CA#12`, `nl1`. Two letters are often just a word, so what is around them
    /// has to look like the name of a server.
    private mutating func readCodes(_ words: [Word], _ named: [Int: (end: Int, places: Set<String>)], _ isHost: Bool) {
        guard let lead = words.firstIndex(where: { !$0.isNeutral }) else { return }
        /// Nothing but numbers and words like `wg` from there on.
        let isQuiet = { (place: Int) in words.dropFirst(place).allSatisfy(\.isNeutral) }

        for (place, word) in words.enumerated() where word.text.count == 3 && !word.isNumber {
            // `yyz-359`, alone or in front
            guard place == lead, isQuiet(place + 1), let there = Lexicon.airports[word.text] else { continue }
            let hasNumber = words.count > place + 1 && words[place + 1].isNumber
            if hasNumber, there.count == 1, Lexicon.clear.contains(word.text) { cities.formUnion(there) } else { maybe.formUnion(there) }
        }

        // `US-CA`: this `CA` was California, and isn't Canada as well.
        var state = -1
        for (place, word) in words.enumerated() where word.text.count == 2 && place != state {
            let country = word.text == "uk" ? "gb" : word.text
            let next = words.count > place + 1 ? words[place + 1] : nil
            let (isLead, isPlain) = (place == lead, Lexicon.plain.contains(country))

            // `Dallas TX`
            if word.isUpper, let city = named.first(where: { $0.value.end == place }) {
                let there = city.value.places.filter { Places.place($0)?.region.lowercased() == word.text }
                if !there.isEmpty {
                    cities = cities.subtracting(city.value.places).union(there)
                    continue
                }
                // `London ON`, `Naples FL`: not the famous one, but a namesake in America that isn't in the table.
                let around = Set(city.value.places.map { String($0.prefix(2)) })
                let isPart = next?.isNumber == true && next?.gap.isEmpty == true
                if let state = ["us", "ca"].compactMap({ Places.states["\($0) \(word.text)"] }).first, !isPart, !Lexicon.words.contains(word.text),
                    around.isDisjoint(with: said.union(flags).union([country, String(state.prefix(2))]))
                {
                    cities.subtract(city.value.places)
                    maybe.subtract(city.value.places)
                    maybe.insert(state)
                    continue
                }
            }

            guard Places.country(country) != nil else { continue }

            // `CH-US#1` goes in at one country and comes out at the other.
            if word.isUpper, Lexicon.entries.contains(country), let next, next.isUpper, next.text.count == 2, words.count > place + 2, words[place + 2].isNumber,
                case let exit = next.text == "uk" ? "gb" : next.text, Places.country(exit) != nil
            {
                codes = [exit]
                return
            }

            // `London UK`, `in-mumbai`
            let before = named.values.filter { $0.end <= place }.reduce(Set()) { $0.union($1.places) }
            let after = named[place + 1]?.places ?? []
            let isSaid = { (places: Set<String>) in places.contains { $0.hasPrefix(country + "-") } }
            if isSaid(after) && (isLead || word.isUpper) || isSaid(before) && (isPlain || word.isUpper) {
                codes.insert(country)
                continue
            }

            // `us-lax`, `US-CA#12`, `au-nsw1`
            if let next, !next.isNumber, isLead || word.isUpper, let city = Lexicon.city(next.text, in: country, guesses: isLead && (isPlain || isHost)) {
                let isEnd = isQuiet(place + 2) || named[place + 2] != nil
                if isEnd || isPlain && next.text.count == 3 {
                    codes.insert(country)
                    cities.insert(city)
                    state = place + 1
                    continue
                }
            }

            let hasNumber = next?.isNumber == true
            let isAttached = hasNumber && next?.gap.isEmpty == true
            let digits = hasNumber ? next?.text.count ?? 0 : 0
            let isAlone = isQuiet(place + 1)
            let isSure: Bool
            if hasNumber, next?.gap == "#", isAlone {
                // Only servers are called `IT#12`.
                isSure = word.isUpper || isPlain
            } else if isHost, isLead, isPlain {
                // `us-bdn` and the like, if the city isn't known
                isSure = isAlone || isAttached || next?.gap == "-" && (next?.text.count ?? 9) <= 3
            } else if isPlain {
                // `ca.conf` is more often a certificate.
                isSure = isAlone && (hasNumber || isLead && (word.isUpper || country != "ca")) || isLead && isAttached
            } else if Lexicon.odd.contains(country) {
                let isNode = words[..<place].contains { Lexicon.servers.contains($0.text) }
                isSure = isHost && (isServer || isNode) && isLead && isAlone && hasNumber
            } else if isHost {
                isSure = isLead && isAlone && hasNumber
            } else {
                // `IT-FREE-2` and `no167`, but not `it-2` and `no1`
                let isServer = word.isUpper && words.dropFirst(place + 1).contains(where: \.isNumber) || isAttached && (2...4).contains(digits)
                isSure = isLead && isAlone && isServer && digits <= 4
            }
            if isSure { codes.insert(country) }
            if !isSure, isLead, isPlain, word.isUpper, !after.isEmpty { isContradiction = true }
        }
    }
}

/// All the words, sorted out once.
private enum Lexicon {
    struct Entry {
        var countries: Set<String> = []
        var cities: Set<String> = []
        var maybe: Set<String> = []
    }

    static let longest = 6

    /// Names as `new york` and as `newyork`.
    static let names: [String: Entry] = {
        var names: [String: Entry] = [:]
        func add(_ name: String, _ work: (inout Entry, Bool) -> Void) {
            let clean = PlaceReader.plain(name).split { !$0.isLetter && !$0.isNumber }.map(String.init)
            for one in Set([clean.joined(separator: " "), clean.joined()]) where one.count > 3 { work(&names[one, default: Entry()], name.hasPrefix("?")) }
        }
        for city in Places.cityRows {
            for name in city.names where name.contains(where: \.isWhitespace) || name.count > 3 {
                add(name) { entry, isWord in if isWord { entry.maybe.insert(city.code) } else { entry.cities.insert(city.code) } }
            }
        }
        for country in Places.countryRows {
            // One that is also a name can't be told from the person. Its code or its flag can.
            for name in country.names where !name.hasPrefix("?") && !isUnspaced(name) { add(name) { entry, _ in entry.countries.insert(country.code) } }
        }
        names["usa"] = Entry(countries: ["us"])
        names["uae"] = Entry(countries: ["ae"])
        // The country has the name as well, and says less: `Mexico 1` may be anywhere there.
        for (name, entry) in names where !entry.countries.isEmpty && !entry.cities.isEmpty {
            names[name]?.cities = entry.cities.filter { city in entry.countries.contains { Places.wholeCountry($0) == city } }
        }
        return names
    }()

    /// Written without spaces, so they are looked for anywhere.
    static let unspaced: [(String, String)] = Places.countryRows.flatMap { country in
        country.names.filter(isUnspaced).map { ($0, country.code) }
    }

    private static func isUnspaced(_ name: String) -> Bool { name.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }

    /// Three letters, from airports or as others shorten a city.
    static let airports: [String: Set<String>] = {
        var airports: [String: Set<String>] = [:]
        for city in Places.cityRows where !Places.isState(city.code) {
            for code in [String(city.code.suffix(3))] + city.names where code.count == 3 { airports[code, default: []].insert(city.code) }
        }
        return airports
    }()

    /// What a country's own names begin with, by country.
    private static let starts: [String: [(String, String)]] = Dictionary(
        grouping: Places.cityRows.filter { !Places.isState($0.code) }.flatMap { city in
            Set(city.names.map { PlaceReader.plain($0).filter(\.isLetter) }).map { ($0, city.code) }
        }) { String($0.1.prefix(2)) }

    /// A city or a state by its short name.
    static func city(_ short: String, in country: String, guesses: Bool) -> String? {
        if let state = Places.states["\(country) \(short)"] { return state }
        guard short.count == 3 else { return nil }
        let known = airports[short, default: []].filter { $0.hasPrefix(country + "-") }
        if known.count == 1 { return known.first }
        guard guesses, known.isEmpty else { return nil }
        let begun = Set(starts[country, default: []].filter { $0.0.hasPrefix(short) }.map(\.1))
        return begun.count == 1 ? begun.first : nil
    }

    /// Airports that are neither a word nor a name.
    static let clear: Set<String> = [
        "akl", "ams", "arn", "atl", "bkk", "cdg", "cph", "dfw", "fco", "fra", "gru", "hkg", "iad", "icn", "jfk", "jnb", "kul", "lax", "lhr",
        "mxp", "nrt", "nyc", "ord", "otp", "phx", "sfo", "sjc", "slc", "tyo", "waw", "yul", "yvr", "yyc", "yyz", "zrh",
    ]

    /// States whose short name is a word: `London OK`.
    static let words: Set<String> = ["hi", "in", "me", "ok", "or"]

    /// Countries whose code isn't a word people name their devices with.
    static let plain: Set<String> = [
        "ae", "ar", "au", "bg", "br", "ca", "ch", "cl", "cy", "cz", "de", "dk", "ee", "eg", "es", "fi", "fr", "gb", "gr", "hk", "hu", "ie", "jp",
        "kr", "kz", "lt", "lu", "lv", "nl", "nz", "ph", "pl", "pt", "ro", "rs", "ru", "se", "sg", "sk", "th", "tr", "tw", "ua", "us", "vn", "za",
    ]

    /// Codes that are something else far more often: a router, a console, a mail server.
    static let odd: Set<String> = [
        "ad", "ai", "as", "ax", "bt", "cc", "cd", "cm", "gl", "gs", "gw", "im", "io", "mc", "mk", "ms", "mt", "mx", "pa", "pm", "pr", "ps", "qa", "sd",
        "sh", "sm", "tc", "tm", "tv", "vc", "vi", "ws",
    ]

    /// Where providers let people in who want to come out somewhere else.
    static let entries: Set<String> = ["ch", "is", "se"]

    static let servers: Set<String> = ["node", "server", "vpn", "wg", "wireguard"]

    /// What files are called when nobody gave them a name.
    static let empty: Set<String> = ["client", "default", "download", "file", "my", "new", "peer", "profile", "tun", "tunnel", "untitled", "utun"]

    static let neutral: Set<String> = [
        "basic", "central", "conf", "config", "core", "dedicated", "dns", "east", "exit", "fast", "free", "gaming", "gratuit", "gw", "ip", "ipv", "node",
        "nodns", "north", "p", "pf", "plus", "premium", "pro", "prod", "relay", "secure", "server", "serveur", "serverlist", "south", "st", "standard", "stream",
        "streaming", "tcp", "tor", "torrent", "udp", "v", "virtual", "vpn", "west", "wg", "wireguard",
    ]
}

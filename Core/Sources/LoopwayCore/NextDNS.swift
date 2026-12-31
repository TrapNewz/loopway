import Foundation

/// NextDNS as a client sees it, with the user's own account: which addresses and which answers.
/// The network is elsewhere, so that everything here is tested without one.
/// https://docs.nextdns.io/api-reference/quickstart
public enum NextDNS {
    /// What the tunnel has to know to use it. Not the API key: that stays with the app.
    public struct Resolver: Hashable, Codable, Sendable {
        public var profile: String

        /// Only what may stand in an address.
        public init?(profile: String) {
            guard (4...32).contains(profile.count), profile.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || (65...90).contains($0) }) else { return nil }
            self.profile = profile
        }

        /// Checked again: it becomes part of an address.
        public init(from decoder: any Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            guard let checked = Resolver(profile: try box.decode(String.self, forKey: .profile)) else {
                throw DecodingError.dataCorruptedError(forKey: .profile, in: box, debugDescription: "not a profile")
            }
            self = checked
        }

        /// The ones NextDNS's own client starts with.
        /// https://github.com/nextdns/nextdns/blob/master/run.go
        public static let addresses = ["45.90.28.0", "45.90.30.0", "2a07:a8c0::", "2a07:a8c1::"]
        /// For DNS over HTTPS. The last part is the name NextDNS shows for this iPhone.
        public var url: URL { URL(string: "https://dns.nextdns.io/\(profile)/Loopway")! }
        /// For DNS over TLS.
        public var host: String { "\(profile).dns.nextdns.io" }
    }

    /// The key of the user's account. Whoever has it can read every lookup, so it can't be printed
    /// by accident. It isn't `Codable` either: only the app's Keychain gets it, never the extension.
    public struct Key: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        /// Only for the Keychain and the request.
        public let text: String

        /// What was pasted, without the space around it. Nothing that could break out of a request.
        public init?(_ pasted: String) {
            let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (16...200).contains(text.utf8.count), text.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
            self.text = text
        }

        public var description: String { "hidden" }
        public var debugDescription: String { "hidden" }
        public var customMirror: Mirror { Mirror(self, children: []) }
    }

    public struct Profile: Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String?
        /// A second name for it, like `fp0123456789abcdef`. NextDNS uses it to say which profile a
        /// lookup arrived at.
        public var fingerprint: String?

        public init(id: String, name: String?, fingerprint: String? = nil) { (self.id, self.name, self.fingerprint) = (id, name, fingerprint) }
    }

    public enum Range: String, CaseIterable, Sendable, Codable { case day, week, month }

    /// A name and how often it was asked for.
    public struct Count: Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var queries: Int

        public init(id: String, name: String, queries: Int) { (self.id, self.name, self.queries) = (id, name, queries) }
    }

    /// One bar of the chart.
    public struct Slot: Hashable, Sendable, Identifiable {
        public var start: Date
        public var total: Int
        public var blocked: Int
        public var id: Date { start }

        public init(start: Date, total: Int, blocked: Int) { (self.start, self.total, self.blocked) = (start, total, blocked) }
    }

    public struct Dashboard: Equatable, Sendable {
        public var range: Range
        public var total = 0
        public var blocked = 0
        /// Part of the queries that came encrypted, 0 to 1. Nothing without queries.
        public var encrypted: Double?
        public var slots: [Slot] = []
        public var topDomains: [Count] = []
        public var topBlocked: [Count] = []
        /// Which lists or rules blocked.
        public var reasons: [Count] = []
        public var devices: [Count] = []

        public init(range: Range) { self.range = range }

        /// 0 to 1.
        public var blockedPart: Double { total > 0 ? Double(blocked) / Double(total) : 0 }
    }

    public enum Problem: Error, Equatable, Sendable {
        /// The key isn't right, or was taken back.
        case wrongKey
        /// The profile doesn't exist anymore, or isn't open to this key.
        case noProfile
        /// Too many questions. Later again.
        case tooMany
        case offline
        case other(String)
    }

    /// Whether this iPhone's lookups really go through NextDNS right now.
    public enum Usage: Equatable, Sendable {
        case unknown, checking
        /// With the way it travels, like "DOH".
        case active(way: String)
        /// NextDNS, but not with the profile chosen here.
        case otherProfile
        case inactive
        /// No answer. That says nothing about the lookups.
        case offline
        /// An answer, but not one that says yes or no.
        case unclear
    }
}

// MARK: Questions

extension NextDNS {
    /// The parts of the dashboard, one question each.
    public enum Part: CaseIterable, Sendable {
        case status, slots, domains, blocked, reasons, devices, encryption

        /// `zone` is where midnight is for the bars, and `language` the one for the names of lists.
        public func url(_ resolver: Resolver, _ range: Range, zone: String, language: String) -> URL {
            let from = switch range {
            case .day: "from=-1d"
            case .week: "from=-7d"
            case .month: "from=-30d"
            }
            let zone = zone.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "_-"))) ?? "GMT"
            let question = switch self {
            case .status: "status?\(from)"
            // Whole hours and days of the clock on the wall. The first and the last one aren't
            // over yet, but without them the bars wouldn't add up to the total.
            case .slots: "status;series?\(from)&interval=\(range == .day ? "1h" : "1d")&alignment=clock&timezone=\(zone)&partials=all"
            case .domains: "domains?\(from)&root=true"
            case .blocked: "domains?\(from)&status=blocked"
            case .reasons: "reasons?\(from)&locale=\(language)"
            case .devices: "devices?\(from)"
            case .encryption: "encryption?\(from)"
            }
            // Every piece is made here or was checked. `URLComponents` would write the ";" in a way
            // NextDNS doesn't know.
            return URL(string: "\(profilesURL.absoluteString)/\(resolver.profile)/analytics/\(question)")!
        }
    }

    public static let profilesURL = URL(string: "https://api.nextdns.io/profiles")!
    /// Says how a lookup of this phone arrived. The key is never sent there.
    public static let testURL = URL(string: "https://test.nextdns.io/")!
    /// `testURL` answers this name with the bare facts, and everyone else with a web page that has
    /// to be run in a browser. NextDNS's own tool, github.com/nextdns/diag, asks like this too.
    public static let testAgent = "curl"
}

// MARK: Answers

extension NextDNS {
    public struct Answer: Sendable {
        public var data: Data
        /// Of HTTP.
        public var status: Int

        public init(data: Data, status: Int) { (self.data, self.status) = (data, status) }
    }

    /// Far more than any answer has.
    public static let mostBytes = 1 << 20
    /// The ID of the group for devices that don't say who they are.
    public static let unidentified = "__UNIDENTIFIED__"

    public static func profiles(_ answer: Answer) throws(Problem) -> [Profile] {
        try read(answer).data.compactMap { row in
            guard let id = row.id, Resolver(profile: id) != nil else { return nil }
            return Profile(id: id, name: row.name, fingerprint: row.fingerprint)
        }
    }

    /// Everything that could be in a row. The API is a beta, so nothing is taken for granted.
    private struct Row: Decodable {
        var id, name, fingerprint, model, status, domain: String?
        var encrypted: Bool?
        /// One number, or one for each bar.
        var queries = 0
        var series: [Int] = []

        enum CodingKeys: CodingKey { case id, name, fingerprint, model, status, domain, encrypted, queries }

        init(from decoder: any Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            let text = { (key: CodingKeys) -> String? in
                let found = (try? box.decode(String.self, forKey: key))?.trimmingCharacters(in: .whitespacesAndNewlines)
                return found.flatMap { $0.isEmpty ? nil : String($0.prefix(300)) }
            }
            (id, name, fingerprint, model) = (text(.id), text(.name), text(.fingerprint), text(.model))
            (status, domain, encrypted) = (text(.status), text(.domain), try? box.decode(Bool.self, forKey: .encrypted))
            queries = (try? box.decode(Number.self, forKey: .queries))?.value ?? 0
            series = (try? box.decode([Number].self, forKey: .queries))?.map(\.value) ?? []
        }
    }

    /// Never below zero, and small enough that a sum of many can't overflow.
    private struct Number: Decodable {
        var value = 0
        init(from decoder: any Decoder) throws {
            let number = (try? decoder.singleValueContainer().decode(Double.self)) ?? 0
            value = Int(min(max(number, 0), 1e12))
        }
    }

    /// One strange entry doesn't spoil the others.
    private struct Maybe<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    private struct Body: Decodable {
        struct Meta: Decodable { var series: Series? }
        struct Series: Decodable { var times: [Maybe<String>]? }
        struct Failure: Decodable { var code: String? }

        var data: [Maybe<Row>]?
        var meta: Maybe<Meta>?
        var errors: [Maybe<Failure>]?
    }

    private static func read(_ answer: Answer) throws(Problem) -> (data: [Row], times: [String?]) {
        let body = answer.data.count <= mostBytes ? try? JSONDecoder().decode(Body.self, from: answer.data) : nil
        // Errors come with status 200 as well.
        let codes = body?.errors?.map { $0.value?.code ?? "" } ?? []
        guard answer.status == 200, codes.isEmpty else { throw problem(answer.status, codes, isTheirs: body?.errors != nil) }
        guard let rows = body?.data else { throw .other("answer") }
        return (rows.prefix(1000).compactMap(\.value), body?.meta?.value?.series?.times?.prefix(1000).map(\.value) ?? [])
    }

    /// `isTheirs`: NextDNS's own words. A filter or a Wi-Fi page on the way can refuse as well, and
    /// that says nothing about the key or the profile.
    private static func problem(_ status: Int, _ codes: [String], isTheirs: Bool) -> Problem {
        if codes.contains("authRequired") { return .wrongKey }
        if codes.contains("insufficientRole") || codes.contains("notFound") { return .noProfile }
        if codes.contains("rateLimit") { return .tooMany }
        switch status {
        case 401 where isTheirs, 403 where isTheirs: return .wrongKey
        case 404 where isTheirs: return .noProfile
        case 429: return .tooMany
        default:
            // Shown to people, so only something that is a plain word. Never a repeated key.
            let word = codes.first { (1...30).contains($0.utf8.count) && $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) } }
            return .other(word ?? "\(status)")
        }
    }
}

extension NextDNS.Dashboard {
    /// Everything that was answered. A part that wasn't stays as it was, if the old numbers are of
    /// the same range. Nothing at all if even the sum is missing: zero would be a lie.
    /// `isNew` says whether the sum was answered, and the problem is the one that matters most.
    /// `zone` is the one the bars were asked for.
    public static func made(
        from parts: [NextDNS.Part: Result<NextDNS.Answer, NextDNS.Problem>], range: NextDNS.Range, old: Self?, now: Date = Date(), zone: TimeZone = .current
    ) -> (board: Self?, isNew: Bool, problem: NextDNS.Problem?) {
        let old = old?.range == range ? old : nil
        var new = old ?? Self(range: range)
        var problems: [NextDNS.Problem] = []
        var (hasSum, hasBars) = (false, false)
        for part in NextDNS.Part.allCases {
            guard let result = parts[part] else { continue }
            do throws(NextDNS.Problem) {
                try new.take(part, NextDNS.read(result.get()), now, zone)
                if part == .status { hasSum = true }
                if part == .slots { hasBars = true }
            } catch { problems.append(error) }
        }
        if !hasSum, hasBars {
            new.total = new.slots.reduce(0) { $0 + $1.total }
            new.blocked = new.slots.reduce(0) { $0 + $1.blocked }
        }
        let isNew = hasSum || hasBars
        // With numbers there, the key and the profile are right, and only this part was refused.
        if isNew { problems = problems.map { $0 == .wrongKey ? .other("authRequired") : $0 == .noProfile ? .other("insufficientRole") : $0 } }
        return (isNew ? new : old, isNew, problems.first { $0 == .wrongKey } ?? problems.first)
    }

    private mutating func take(_ part: NextDNS.Part, _ answer: (data: [NextDNS.Row], times: [String?]), _ now: Date, _ zone: TimeZone) {
        let rows = answer.data
        switch part {
        case .status:
            total = rows.reduce(0) { $0 + $1.queries }
            blocked = rows.reduce(0) { $0 + ($1.status == "blocked" ? $1.queries : 0) }
        case .slots:
            let found: [NextDNS.Slot] = answer.times.enumerated().compactMap { place, time in
                guard let start = time.flatMap(Self.date) else { return nil }
                let sum = { (rows: [NextDNS.Row]) in rows.reduce(0) { $0 + ($1.series.indices.contains(place) ? $1.series[place] : 0) } }
                return NextDNS.Slot(start: start, total: sum(rows), blocked: sum(rows.filter { $0.status == "blocked" }))
            }
            .sorted { $0.start < $1.start }
            slots = Self.filled(found, range, now, zone)
        case .domains: topDomains = Self.counts(rows) { $0.domain.map { ($0, $0) } }
        case .blocked: topBlocked = Self.counts(rows) { $0.domain.map { ($0, $0) } }
        case .reasons: reasons = Self.counts(rows) { row in row.id.map { ($0, row.name ?? $0) } }
        case .devices:
            devices = Self.counts(rows) { row in row.id.map { ($0, row.name ?? row.model ?? ($0 == NextDNS.unidentified ? "?" : $0)) } }
        case .encryption:
            let all = rows.reduce(0) { $0 + $1.queries }
            encrypted = all > 0 ? Double(rows.reduce(0) { $0 + ($1.encrypted == true ? $1.queries : 0) }) / Double(all) : nil
        }
    }

    /// One bar for every hour or day of the range. Without the quiet ones the others would stand
    /// beside each other as if no time had passed. If the times aren't on the hour or at midnight,
    /// they stay as they came.
    private static func filled(_ slots: [NextDNS.Slot], _ range: NextDNS.Range, _ now: Date, _ zone: TimeZone) -> [NextDNS.Slot] {
        guard let first = slots.first, let last = slots.last else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let days = range == .day ? 1 : range == .week ? 7 : 30
        let begin = now.addingTimeInterval(Double(-days) * 86_400)
        // Counted in days of the calendar: one has 23 or 25 hours when the clocks change.
        // And in a few places a day begins at one, because midnight is left out.
        let start = { (place: Int) -> Date? in
            guard range != .day else { return calendar.date(byAdding: .hour, value: place, to: first.start) }
            return calendar.date(byAdding: .day, value: place, to: first.start).map(calendar.startOfDay)
        }
        var places = 0...0
        while places.count <= 60, let one = start(places.lowerBound), one > begin { places = places.lowerBound - 1...places.upperBound }
        while places.count <= 60, let one = start(places.upperBound + 1), one <= max(now, last.start) { places = places.lowerBound...places.upperBound + 1 }
        let known = Dictionary(slots.map { ($0.start, $0) }) { old, _ in old }
        let all = places.compactMap(start).map { known[$0] ?? NextDNS.Slot(start: $0, total: 0, blocked: 0) }
        return places.count <= 60 && known.keys.allSatisfy(Set(all.map(\.start)).contains) ? all : slots
    }

    /// The ten biggest, as NextDNS sorted them. Each ID once: lists on the screen need that.
    private static func counts(_ rows: [NextDNS.Row], _ names: (NextDNS.Row) -> (id: String, name: String)?) -> [NextDNS.Count] {
        var seen: Set<String> = []
        let all = rows.compactMap { row in names(row).map { NextDNS.Count(id: $0.id, name: $0.name, queries: row.queries) } }
        return Array(all.filter { seen.insert($0.id).inserted }.prefix(10))
    }

    /// With or without parts of a second.
    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }
}

// MARK: Whether it is in use

extension NextDNS {
    /// Reads the answer of `testURL`. It names the profile by its fingerprint, so `known` is needed
    /// to compare it with the ID. Whoever only typed an ID, without an account here, hears that it
    /// is in use as soon as it is any profile.
    /// Only NextDNS's own word counts as a no. Anything else means that nobody knows.
    public static func usage(_ data: Data, profile: String?, known: [Profile]) -> Usage {
        struct Found: Decodable { var status: String, `protocol`: Maybe<String>?, profile: Maybe<String>? }
        // A page to sign in to a Wi-Fi network answers too, but not like this.
        guard data.count <= mostBytes, let found = try? JSONDecoder().decode(Found.self, from: data) else { return .unclear }
        guard found.status == "ok" else { return found.status == "unconfigured" ? .inactive : .unclear }
        guard let arrived = found.profile?.value, !arrived.isEmpty else { return .otherProfile }
        // Some keyboards begin with a capital letter.
        let profile = profile?.lowercased()
        if arrived.lowercased() != profile {
            let mine = known.first { $0.id.lowercased() == profile }?.fingerprint
            // Another one for sure, or one that can't be compared.
            if mine != nil || profile == nil || known.contains(where: { $0.fingerprint == arrived || $0.id == arrived }), mine != arrived { return .otherProfile }
        }
        return .active(way: String((found.protocol?.value ?? "").prefix(12)))
    }
}

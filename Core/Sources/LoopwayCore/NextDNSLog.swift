import Foundation

/// The log of a NextDNS profile: what its devices looked up, and what became of it.
/// It says which sites someone visits. So it is only kept in memory, and nothing here can be
/// saved or printed by accident.
/// https://docs.nextdns.io/api-reference/logs/list
extension NextDNS {
    public struct Lookup: Equatable, Sendable, Identifiable, CustomStringConvertible, CustomReflectable {
        public enum Verdict: Equatable, Sendable {
            /// Asked for, and nothing special.
            case plain
            case blocked
            /// It would have been blocked, but the user's own list lets it through.
            case allowed
            /// Answered with another address than the usual one.
            case rewritten
            case failed
        }

        /// Counted here. NextDNS gives the same one to lookups of the same millisecond.
        public var id = 0
        public var date: Date
        /// Nothing if the profile doesn't record names.
        public var domain: String?
        public var verdict: Verdict
        /// The lists and rules that decided, by name.
        public var reasons: [String]
        public var device: String?

        public init(date: Date, domain: String?, verdict: Verdict, reasons: [String] = [], device: String? = nil) {
            (self.date, self.domain, self.verdict, self.reasons, self.device) = (date, domain, verdict, reasons, device)
        }

        public var description: String { "hidden" }
        public var customMirror: Mirror { Mirror(self, children: []) }
    }

    /// Which lookups to show.
    public struct LogFilter: Hashable, Sendable {
        public var isBlockedOnly = false
        /// A part of the domain.
        public var words = ""

        public init(isBlockedOnly: Bool = false, words: String = "") { (self.isBlockedOnly, self.words) = (isBlockedOnly, words) }

        /// NextDNS tells capital letters from small ones, and domains are recorded with small ones.
        /// A name with accents is asked for in another way anyway.
        var wanted: String { String(words.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().prefix(253)) }
    }

    /// Lookups per question. Enough to fill a few screens.
    static let logPage = 100

    /// Newest first. `cursor` is where the page before ended.
    public static func logURL(_ resolver: Resolver, _ filter: LogFilter, language: String, after cursor: String? = nil) -> URL {
        url(resolver, "logs", filter, language, ["limit=\(logPage)"] + (cursor.map { ["cursor=\(escaped($0))"] } ?? []))
    }

    /// New ones as they come, after the one called `id`. Without it, from now on.
    /// https://docs.nextdns.io/api-reference/logs/stream
    public static func streamURL(_ resolver: Resolver, _ filter: LogFilter, language: String, after id: String?) -> URL {
        url(resolver, "logs/stream", filter, language, id.map { ["id=\(escaped($0))"] } ?? [])
    }

    /// Whether anything is recorded at all.
    public static func logSettingsURL(_ resolver: Resolver) -> URL { URL(string: "\(profilesURL.absoluteString)/\(resolver.profile)/settings/logs")! }

    private static func url(_ resolver: Resolver, _ path: String, _ filter: LogFilter, _ language: String, _ more: [String]) -> URL {
        var parts = ["locale=\(escaped(language))"] + more
        if filter.isBlockedOnly { parts.append("status=blocked") }
        if !filter.wanted.isEmpty { parts.append("search=\(escaped(filter.wanted))") }
        // Every piece was made here or is escaped.
        return URL(string: "\(profilesURL.absoluteString)/\(resolver.profile)/\(path)?\(parts.joined(separator: "&"))")!
    }

    private static func escaped(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}

// MARK: Answers

extension NextDNS {
    public struct LogPage: Sendable {
        /// Newest first.
        public var lookups: [Lookup]
        /// For the page after this one, if there is one.
        public var cursor: String?
        /// Where the stream goes on.
        public var stream: String?

        public init(lookups: [Lookup], cursor: String? = nil, stream: String? = nil) { (self.lookups, self.cursor, self.stream) = (lookups, cursor, stream) }
    }

    public struct LogSettings: Equatable, Sendable {
        public var isOn: Bool
        public var hidesDomains: Bool

        public init(isOn: Bool, hidesDomains: Bool = false) { (self.isOn, self.hidesDomains) = (isOn, hidesDomains) }
    }

    /// One lookup, in a page or in the stream. The API is a beta, so nothing is taken for granted.
    private struct LogRow: Decodable {
        struct Reason: Decodable { var id: Maybe<String>?, name: Maybe<String>? }
        struct Device: Decodable { var id: Maybe<String>?, name: Maybe<String>?, model: Maybe<String>? }

        var timestamp: String
        var domain: Maybe<String>?
        var status: Maybe<String>?
        var reasons: Maybe<[Maybe<Reason>]>?
        var device: Maybe<Device>?

        var lookup: Lookup? {
            guard let date = NextDNS.date(timestamp) else { return nil }
            let verdict: Lookup.Verdict = switch status?.value {
            case "blocked": .blocked
            case "allowed": .allowed
            case "rewritten": .rewritten
            case "error": .failed
            default: .plain
            }
            let reasons = reasons?.value?.compactMap { $0.value.flatMap { Self.text($0.name) ?? Self.text($0.id) } } ?? []
            let who = device?.value
            let name = Self.text(who?.name) ?? Self.text(who?.model) ?? Self.text(who?.id).flatMap { $0 == NextDNS.unidentified ? nil : $0 }
            return Lookup(date: date, domain: Self.text(domain), verdict: verdict, reasons: Array(reasons.prefix(5)), device: name)
        }

        /// Short, on one line, and not empty. Whoever gets a device to look something up chooses the
        /// name, so nothing in it may turn the letters around or pile up on one of them.
        private static func text(_ found: Maybe<String>?) -> String? {
            guard let found = found?.value else { return nil }
            var plain = String.UnicodeScalarView()
            plain.append(contentsOf: found.unicodeScalars.filter { $0.properties.isWhitespace || !($0.properties.generalCategory == .control || $0.properties.isBidiControl) })
            let text = String(plain).split(whereSeparator: \.isWhitespace).joined(separator: " ").unicodeScalars.prefix(300)
            return text.isEmpty ? nil : String(text)
        }
    }

    private struct LogBody: Decodable {
        struct Meta: Decodable { var pagination: Maybe<Pagination>?, stream: Maybe<Stream>? }
        struct Pagination: Decodable { var cursor: Maybe<String>? }
        struct Stream: Decodable { var id: Maybe<String>? }

        var data: [Maybe<LogRow>]
        var meta: Maybe<Meta>?
    }

    private struct Refusal: Decodable {
        struct One: Decodable { var code: String? }
        var errors: [Maybe<One>]
    }

    /// Why NextDNS didn't do what was asked, or nothing if it did.
    public static func refusal(_ answer: Answer) -> Problem? {
        do throws(Problem) { try check(answer) } catch { return error }
        return nil
    }

    private static func check(_ answer: Answer) throws(Problem) {
        let errors = answer.data.count <= mostBytes ? (try? JSONDecoder().decode(Refusal.self, from: answer.data))?.errors : nil
        guard answer.status != 200 || errors?.isEmpty == false else { return }
        throw problem(answer.status, errors?.map { $0.value?.code ?? "" } ?? [], isTheirs: errors != nil)
    }

    public static func logPage(_ answer: Answer) throws(Problem) -> LogPage {
        try check(answer)
        guard answer.data.count <= mostBytes, let body = try? JSONDecoder().decode(LogBody.self, from: answer.data) else { throw .other("answer") }
        let meta = body.meta?.value
        let short = { (text: String?) in text.flatMap { (1...500).contains($0.utf8.count) ? $0 : nil } }
        return LogPage(
            lookups: body.data.prefix(1000).compactMap { $0.value?.lookup }, cursor: short(meta?.pagination?.value?.cursor?.value),
            stream: short(meta?.stream?.value?.id?.value))
    }

    public static func logSettings(_ answer: Answer) throws(Problem) -> LogSettings {
        struct Body: Decodable {
            struct Settings: Decodable { var enabled: Bool, drop: Maybe<Drop>? }
            struct Drop: Decodable { var domain: Maybe<Bool>? }
            var data: Settings
        }
        try check(answer)
        guard let found = (try? JSONDecoder().decode(Body.self, from: answer.data))?.data else { throw .other("answer") }
        return LogSettings(isOn: found.enabled, hidesDomains: found.drop?.value?.domain?.value ?? false)
    }

    /// One lookup out of the stream.
    public static func lookup(_ event: Event) -> Lookup? { (try? JSONDecoder().decode(LogRow.self, from: event.data))?.lookup }

    // MARK: The stream

    /// Something the server sent by itself.
    public struct Event: Equatable, Sendable {
        /// Where to go on after this one.
        public var id: String?
        public var data: Data

        public init(id: String?, data: Data) { (self.id, self.data) = (id, data) }
    }

    /// Reads "server-sent events" byte by byte. Lines can come in any pieces.
    /// https://html.spec.whatwg.org/multipage/server-sent-events.html#parsing-an-event-stream
    public struct EventReader: Sendable {
        private var line: [UInt8] = []
        private var data: [UInt8] = []
        private var hasData = false
        private var id: String?
        private var wasReturn = false
        /// Too long to be a lookup. It is skipped to its end.
        private var isTooLong = false
        static let mostBytes = 1 << 16

        public init() {}

        /// Answers with an event when this byte ended one.
        public mutating func read(_ byte: UInt8) -> Event? {
            // A line ends with "\n", "\r" or both.
            defer { wasReturn = byte == 13 }
            switch byte {
            case 10 where wasReturn: return nil
            case 10, 13:
                defer { line.removeAll(keepingCapacity: true) }
                return endLine()
            default:
                if line.count < Self.mostBytes { line.append(byte) } else { isTooLong = true }
                return nil
            }
        }

        private mutating func endLine() -> Event? {
            guard !line.isEmpty else {
                defer { (data, hasData, isTooLong) = ([], false, false) }
                return hasData && !isTooLong ? Event(id: id, data: Data(data)) : nil
            }
            // Only there to keep the line open.
            guard let end = line.firstIndex(of: 58) else { return nil }
            guard end > 0 else { return nil }
            var value = line[(end + 1)...]
            if value.first == 32 { value.removeFirst() }
            switch String(decoding: line[..<end], as: UTF8.self) {
            case "data":
                if data.count + value.count > Self.mostBytes { isTooLong = true } else {
                    if hasData { data.append(10) }
                    data += value
                }
                hasData = true
            case "id":
                let text = String(decoding: value, as: UTF8.self)
                if text.utf8.count <= 500, !text.contains("\0") { id = text.isEmpty ? nil : text }
            default: break
            }
            return nil
        }
    }
}

// MARK: What is on the screen

/// The lookups that were loaded, newest first, and where to go on at both ends.
public struct LookupList: Sendable {
    /// More would only cost memory. Nobody reads that far.
    public static let most = 1000

    public private(set) var all: [NextDNS.Lookup] = []
    /// For older ones, if there are some.
    public private(set) var cursor: String?
    /// The newest one that came. The stream goes on after it.
    public private(set) var last: String?
    private var count = 0

    public init() {}

    public var hasOlder: Bool { cursor != nil && all.count < Self.most }

    /// A first page, instead of everything there was.
    public mutating func start(_ page: NextDNS.LogPage) {
        all = numbered(page.lookups)
        (cursor, last) = (page.cursor, page.stream)
    }

    public mutating func addOlder(_ page: NextDNS.LogPage) {
        // The same place again means that there is nothing before it.
        cursor = page.cursor == cursor ? nil : page.cursor
        all += numbered(page.lookups)
        cut()
    }

    /// Oldest first, as they come out of the stream.
    public mutating func add(_ new: [NextDNS.Lookup], last id: String? = nil) {
        all.insert(contentsOf: numbered(new).reversed(), at: 0)
        last = id ?? last
        cut()
    }

    private mutating func numbered(_ new: [NextDNS.Lookup]) -> [NextDNS.Lookup] {
        new.map { one in
            count += 1
            var one = one
            one.id = count
            return one
        }
    }

    /// Where the end was cut off, the next page wouldn't fit anymore.
    private mutating func cut() {
        guard all.count > Self.most else { return }
        all.removeLast(all.count - Self.most)
        cursor = nil
    }
}

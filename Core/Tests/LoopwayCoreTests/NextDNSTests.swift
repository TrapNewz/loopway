import Foundation
import Testing

@testable import LoopwayCore

/// All answers here are made up.
@Suite struct NextDNSTests {
    private let resolver = NextDNS.Resolver(profile: "abc123")!

    private func problem(_ work: () throws -> some Any) -> NextDNS.Problem? {
        do { _ = try work() } catch { return error as? NextDNS.Problem }
        return nil
    }

    // MARK: The key

    @Test func theKeyCannotBePrinted() throws {
        let text = "0123456789abcdef0123"
        let key = try #require(NextDNS.Key(" \(text)\n"))
        #expect(key.text == text)
        var dumped = ""
        dump(key, to: &dumped)
        for shown in ["\(key)", String(reflecting: key), "\(Optional(key) as Any)", "\([key])", dumped] {
            #expect(!shown.contains(text) && (shown.contains("hidden")), "\(shown.count)")
        }
        // Nothing that could end the line of a request and begin another one.
        for bad in ["", "short", "0123456789\r\nX: 1", "0123456789 abcdef", "0123456789\u{e9}", String(repeating: "a", count: 300)] { #expect(NextDNS.Key(bad) == nil) }
    }

    @Test func profilesThatMayStandInAnAddress() throws {
        for bad in ["", "abc", "../abc", "abc/123", "abc 123", "abc?1", "\u{e9}abcd", String(repeating: "a", count: 33)] { #expect(NextDNS.Resolver(profile: bad) == nil) }
        #expect(throws: (any Error).self) { try JSONDecoder().decode(NextDNS.Resolver.self, from: Data(#"{"profile":"../abc"}"#.utf8)) }
        #expect(try JSONDecoder().decode(NextDNS.Resolver.self, from: JSONEncoder().encode(resolver)) == resolver)
    }

    // MARK: The questions

    @Test func addresses() {
        #expect(NextDNS.profilesURL.absoluteString == "https://api.nextdns.io/profiles")
        let url = { (part: NextDNS.Part, range: NextDNS.Range) in part.url(self.resolver, range, zone: "America/Los_Angeles", language: "fr").absoluteString }
        let base = "https://api.nextdns.io/profiles/abc123/analytics/"
        #expect(url(.status, .day) == base + "status?from=-1d")
        #expect(url(.slots, .day) == base + "status;series?from=-1d&interval=1h&alignment=clock&timezone=America%2FLos_Angeles&partials=all")
        #expect(url(.slots, .month) == base + "status;series?from=-30d&interval=1d&alignment=clock&timezone=America%2FLos_Angeles&partials=all")
        #expect(url(.domains, .week) == base + "domains?from=-7d&root=true")
        #expect(url(.blocked, .week) == base + "domains?from=-7d&status=blocked")
        #expect(url(.reasons, .week) == base + "reasons?from=-7d&locale=fr")
        #expect(url(.devices, .week) == base + "devices?from=-7d" && url(.encryption, .week) == base + "encryption?from=-7d")
        // A plus would arrive as a space.
        #expect(NextDNS.Part.slots.url(resolver, .day, zone: "Etc/GMT+5&x", language: "en").absoluteString.contains("timezone=Etc%2FGMT%2B5%26x&"))
    }

    // MARK: The answers

    @Test func profiles() throws {
        let json = """
            {"data":[{"id":"abc123","name":"Home","role":"owner","fingerprint":"fp0123456789abcdef"},{"id":"abc124","name":null},
             {"id":"abc125","name":" "},{"name":"no id"},{"id":"../x"},{"id":7},"what",null]}
            """
        let profiles = try NextDNS.profiles(.init(data: Data(json.utf8), status: 200))
        #expect(profiles.map(\.id) == ["abc123", "abc124", "abc125"] && profiles.map(\.name) == ["Home", nil, nil])
        #expect(profiles.map(\.fingerprint) == ["fp0123456789abcdef", nil, nil])
        #expect(try NextDNS.profiles(.init(data: Data(#"{"data":[]}"#.utf8), status: 200)).isEmpty)
    }

    @Test func whatWentWrong() {
        let cases: [(String, Int, NextDNS.Problem)] = [
            (#"{"errors":[{"code":"authRequired"}]}"#, 403, .wrongKey), (#"{"errors":[{"code":"authRequired"}]}"#, 200, .wrongKey),
            (#"{"errors":[{}]}"#, 401, .wrongKey), (#"{"errors":[{"code":"insufficientRole"}]}"#, 403, .noProfile),
            (#"{"errors":[{"code":"notFound"}]}"#, 404, .noProfile), (#"{"errors":[{"detail":"x"}]}"#, 404, .noProfile), ("", 429, .tooMany),
            // Someone on the way answered, and not NextDNS. That says nothing about the key.
            ("<html>", 403, .other("403")), ("", 401, .other("401")), ("<html>", 404, .other("404")), ("", 407, .other("407")),
            (#"{"errors":[{"code":"rateLimit"}]}"#, 200, .tooMany), (#"{"errors":[{"code":"timeout"}]}"#, 504, .other("timeout")),
            ("", 502, .other("502")), ("", 302, .other("302")), ("<html>", 200, .other("answer")), ("{}", 200, .other("answer")), ("[]", 200, .other("answer")),
            // Even an error could repeat the key.
            (#"{"errors":[{"code":"bad 0123456789abcdef0123"}]}"#, 400, .other("400")), (#"{"errors":["what"]}"#, 400, .other("400")), (#"{"errors":[]}"#, 200, .other("answer")),
        ]
        for (json, status, expected) in cases {
            #expect(problem { try NextDNS.profiles(.init(data: Data(json.utf8), status: status)) } == expected, "\(json) \(status)")
        }
        let huge = Data(#"{"data":[]}"#.utf8) + Data(repeating: 0x20, count: NextDNS.mostBytes)
        #expect(problem { try NextDNS.profiles(.init(data: huge, status: 200)) } == .other("answer"))
    }

    private func answer(_ json: String, _ status: Int = 200) -> Result<NextDNS.Answer, NextDNS.Problem> { .success(.init(data: Data(json.utf8), status: status)) }

    private var full: [NextDNS.Part: Result<NextDNS.Answer, NextDNS.Problem>] {
        [
            .status: answer(#"{"data":[{"status":"default","queries":75},{"status":"blocked","queries":20},{"status":"allowed","queries":4},{"status":"newkind","queries":1}],"meta":{}}"#),
            .slots: answer("""
                {"data":[{"status":"default","queries":[50,30]},{"status":"blocked","queries":[8,12]}],
                 "meta":{"series":{"times":["2026-12-30T09:00:00.000Z","2026-12-30T10:00:00Z"],"interval":3600}}}
                """),
            .domains: answer(#"{"data":[{"domain":"example.com","root":"example.com","tracker":"x","queries":9},{"queries":5},{"domain":"example.org","queries":3}]}"#),
            .blocked: answer(#"{"data":[{"domain":"ads.example.com","queries":7}]}"#),
            .reasons: answer(#"{"data":[{"id":"blocklist:a","name":"A list","queries":6},{"id":"denylist","queries":1}]}"#),
            .devices: answer(#"{"data":[{"id":"8TD1G","name":"iPhone","queries":60},{"id":"__UNIDENTIFIED__","queries":9},{"id":"X1","model":"Some phone","name":null,"queries":2}]}"#),
            .encryption: answer(#"{"data":[{"encrypted":true,"queries":75},{"encrypted":false,"queries":25}]}"#),
        ]
    }

    @Test func aWholeDashboard() throws {
        let (made, isNew, problem) = NextDNS.Dashboard.made(from: full, range: .day, old: nil)
        let board = try #require(made)
        #expect(isNew && problem == nil && board.range == .day && board.total == 100 && board.blocked == 20 && board.blockedPart == 0.2 && board.encrypted == 0.75)
        let slots = board.slots.filter { $0.total > 0 }
        #expect(slots.map(\.total) == [58, 42] && slots.map(\.blocked) == [8, 12])
        #expect(slots.first?.start == Date(timeIntervalSince1970: 1_798_621_200) && slots.last?.start.timeIntervalSince(slots[0].start) == 3600)
        #expect(board.topDomains.map(\.name) == ["example.com", "example.org"] && board.topBlocked == [.init(id: "ads.example.com", name: "ads.example.com", queries: 7)])
        #expect(board.reasons.map(\.name) == ["A list", "denylist"])
        #expect(board.devices.map(\.id) == ["8TD1G", NextDNS.unidentified, "X1"] && board.devices.map(\.name) == ["iPhone", "?", "Some phone"])
    }

    @Test func nothingAskedYet() throws {
        let empty = Dictionary(uniqueKeysWithValues: NextDNS.Part.allCases.map { ($0, answer(#"{"data":[],"meta":{"series":{"times":[]}}}"#)) })
        let (board, isNew, problem) = NextDNS.Dashboard.made(from: empty, range: .week, old: nil)
        #expect(isNew && problem == nil && board == NextDNS.Dashboard(range: .week) && board?.encrypted == nil && board?.blockedPart == 0)
    }

    @Test func onePartMissingDoesntLoseTheOthers() throws {
        var parts = full
        (parts[.reasons], parts[.domains]) = (.failure(.offline), answer("", 504))
        let (made, isNew, problem) = NextDNS.Dashboard.made(from: parts, range: .day, old: nil)
        let board = try #require(made)
        #expect(isNew && problem != nil && board.total == 100 && board.reasons.isEmpty && board.topDomains.isEmpty && board.devices.count == 3)
        // What was known of the same time stays, of another time it doesn't.
        let whole = NextDNS.Dashboard.made(from: full, range: .day, old: nil).board
        #expect(NextDNS.Dashboard.made(from: parts, range: .day, old: whole).board == whole)
        #expect(NextDNS.Dashboard.made(from: parts, range: .week, old: whole).board?.reasons.isEmpty == true)
    }

    @Test func withoutTheSumTheBarsCount() {
        var parts = full
        parts[.status] = .failure(.tooMany)
        let (board, isNew, problem) = NextDNS.Dashboard.made(from: parts, range: .day, old: nil)
        #expect(isNew && board?.total == 100 && board?.blocked == 20 && problem == .tooMany)
        // Neither: zero would be a lie.
        parts[.slots] = .failure(.offline)
        for old in [nil, NextDNS.Dashboard(range: .week)] { #expect(NextDNS.Dashboard.made(from: parts, range: .day, old: old) == (nil, false, .tooMany)) }
        // Old numbers of the same range are better than none, but they aren't new.
        #expect(NextDNS.Dashboard.made(from: parts, range: .day, old: board) == (board, false, .tooMany))
        // A key that was taken back is the most important thing to say.
        parts[.devices] = answer(#"{"errors":[{"code":"authRequired"}]}"#, 403)
        #expect(NextDNS.Dashboard.made(from: parts, range: .day, old: nil).problem == .wrongKey)
    }

    /// When the numbers came, the key and the profile are right, whatever one of the parts says.
    @Test func numbersProveTheKey() {
        var parts = full
        parts[.reasons] = answer(#"{"errors":[{"code":"insufficientRole"}]}"#, 403)
        #expect(NextDNS.Dashboard.made(from: parts, range: .day, old: nil).problem == .other("insufficientRole"))
        parts[.reasons] = answer(#"{"errors":[{"code":"authRequired"}]}"#, 403)
        #expect(NextDNS.Dashboard.made(from: parts, range: .day, old: nil).problem == .other("authRequired"))
    }

    // MARK: The bars

    private func bars(_ range: NextDNS.Range, _ times: [String], now: String, zone: String = "GMT") throws -> [NextDNS.Slot] {
        let json = #"{"data":[{"status":"default","queries":[\#(times.map { _ in "38" }.joined(separator: ","))]}],"meta":{"series":{"times":[\#(times.map { "\"\($0)\"" }.joined(separator: ","))]}}}"#
        let made = NextDNS.Dashboard.made(from: [.slots: answer(json)], range: range, old: nil, now: try Date(now, strategy: .iso8601), zone: TimeZone(identifier: zone)!)
        return try #require(made.board).slots
    }

    /// One hour with queries is one bar in a day, and not a bar as wide as the day.
    @Test func quietTimesHavePlacesToo() throws {
        let day = try bars(.day, ["2026-12-31T09:00:00.000Z"], now: "2026-12-31T15:20:00Z")
        #expect(day.count == 25 && day.map(\.total).filter { $0 > 0 } == [38] && day[18].total == 38)
        let ends = try [Date("2026-12-30T15:00:00Z", strategy: .iso8601), Date("2026-12-31T15:00:00Z", strategy: .iso8601)]
        #expect([day.first?.start, day.last?.start] == ends)
        // Midnight is where the phone is, and a day in March has 23 hours.
        let week = try bars(.week, ["2027-03-12T05:00:00.000Z", "2027-03-15T04:00:00.000Z"], now: "2027-03-15T15:00:00Z", zone: "America/Toronto")
        #expect(week.count == 8 && week.map(\.total).filter { $0 > 0 } == [38, 38] && week[4].total == 38 && week[7].total == 38)
        #expect(week[7].start.timeIntervalSince(week[6].start) == 23 * 3600)
        #expect(try bars(.month, ["2026-12-31T00:00:00.000Z"], now: "2026-12-31T15:20:00Z").count == 31)
        // In Havana the 8th of March begins at one: the clocks go from midnight to one.
        let havana = try bars(.week, ["2026-03-08T05:00:00.000Z", "2026-03-10T04:00:00.000Z"], now: "2026-03-10T15:00:00Z", zone: "America/Havana")
        #expect(havana.count == 8 && havana[5].total == 38 && havana[6].total == 0 && havana[7].total == 38)
        // Hours begin at half past in some places.
        #expect(try bars(.day, ["2026-12-31T09:30:00.000Z"], now: "2026-12-31T15:20:00Z", zone: "Asia/Kolkata").count == 25)
    }

    @Test func barsThatDontFitStayAsTheyAre() throws {
        let odd = ["2026-12-31T09:00:00.000Z", "2026-12-31T09:20:00.000Z"]
        #expect(try bars(.day, odd, now: "2026-12-31T15:20:00Z").count == 2)
        #expect(try bars(.day, [], now: "2026-12-31T15:20:00Z").isEmpty)
        // A clock that is wrong by years must not make a bar for each hour since then.
        #expect(try bars(.day, ["2020-01-01T09:00:00.000Z"], now: "2026-12-31T15:20:00Z").count <= 60)
    }

    @Test func strangeNumbers() {
        let parts: [NextDNS.Part: Result<NextDNS.Answer, NextDNS.Problem>] = [
            .status: answer(#"{"data":[{"status":"default","queries":9223372036854775807},{"status":"blocked","queries":9223372036854775807},{"status":"x","queries":-5},{"queries":2},{"status":"y","queries":1e300},{"status":"z","queries":"7"}]}"#),
            .slots: answer(#"{"data":[{"status":"default","queries":[1,null,3,4,5]},{"status":"blocked","queries":[2]},{"status":"blocked"}],"meta":{"series":{"times":["2026-12-30T10:00:00.000Z","nonsense","2026-12-30T09:00:00.000Z",5]}}}"#),
            .devices: answer(#"{"data":[{"id":"A","queries":1},{"id":"A","queries":2}]}"#),
            .encryption: answer(#"{"data":[{"encrypted":true,"queries":0}]}"#),
        ]
        let (board, _, _) = NextDNS.Dashboard.made(from: parts, range: .day, old: nil)
        #expect(board.map { $0.total > 0 && $0.blocked > 0 && $0.total >= $0.blocked } == true)
        let slots = board?.slots.filter { $0.total > 0 } ?? []
        #expect(slots.map(\.total) == [3, 3] && slots.map(\.blocked) == [0, 2], "sorted, and nothing without a time")
        #expect(board?.devices.count == 1, "the same ID twice would confuse the list")
        #expect(board?.encrypted == nil)
    }

    @Test func notTooMuch() {
        let rows = (0..<5000).map { #"{"domain":"d\#($0).example","queries":1}"# }.joined(separator: ",")
        let (board, _, _) = NextDNS.Dashboard.made(from: [.status: full[.status]!, .domains: answer(#"{"data":[\#(rows)]}"#)], range: .day, old: nil)
        #expect(board?.topDomains.count == 10)
    }

    // MARK: Whether it is in use

    @Test func usage() {
        let home = NextDNS.Profile(id: "abc123", name: nil, fingerprint: "fp0123456789abcdef")
        let use = { (json: String, profile: String?, known: [NextDNS.Profile]) in NextDNS.usage(Data(json.utf8), profile: profile, known: known) }
        let ok = #"{"status":"ok","protocol":"DOH","profile":"fp0123456789abcdef","client":"192.0.2.9","server":"x"}"#
        // NextDNS answers with the fingerprint of the profile, not with its ID.
        #expect(use(ok, "abc123", [home]) == .active(way: "DOH"))
        #expect(use(ok.replacing("fp0123456789abcdef", with: "abc123"), "abc123", []) == .active(way: "DOH"))
        #expect(use(ok, "abc124", [home, .init(id: "abc124", name: nil, fingerprint: "fp1")]) == .otherProfile)
        #expect(use(ok, "abc124", [home]) == .otherProfile, "it is one that we know, and not this one")
        // Without the account there is no fingerprint to compare. It is NextDNS, and with a profile.
        #expect(use(ok, "abc123", []) == .active(way: "DOH"))
        #expect(use(#"{"status":"ok","protocol":"UDP"}"#, "abc123", [home]) == .otherProfile, "no profile at all")
        #expect(use(#"{"status":"ok","profile":"abc123"}"#, "abc123", [home]) == .active(way: ""))
        // Typed with a capital letter, as some keyboards begin.
        #expect(use(ok, "Abc123", [home]) == .active(way: "DOH") && use(ok.replacing("fp0123456789abcdef", with: "abc123"), "ABC123", []) == .active(way: "DOH"))
        #expect(use(#"{"status":"unconfigured","resolver":"192.0.2.1"}"#, "abc123", [home]) == .inactive)
    }

    /// 0.2.0 said "can't be reached" on a phone that used NextDNS: the page for browsers came back.
    @Test func usageThatNobodyKnowsIsNotANo() {
        let home = NextDNS.Profile(id: "abc123", name: nil, fingerprint: "fp0123456789abcdef")
        let page = "<!doctype html><html><head><title>NextDNS</title></head><body><script src=\"/app.js\"></script></body></html>"
        for odd in [page, "", "[]", "{}", #"{"status":7}"#, #"{"status":"newkind"}"#, #"{"status":""}"#] {
            #expect(NextDNS.usage(Data(odd.utf8), profile: "abc123", known: [home]) == .unclear, "\(odd)")
        }
    }
}

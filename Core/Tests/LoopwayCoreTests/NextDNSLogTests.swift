import Foundation
import Testing

@testable import LoopwayCore

/// All lookups here are made up.
@Suite struct NextDNSLogTests {
    private let resolver = NextDNS.Resolver(profile: "abc123")!

    private func answer(_ text: String, _ status: Int = 200) -> NextDNS.Answer { NextDNS.Answer(data: Data(text.utf8), status: status) }

    private func problem(_ work: () throws -> some Any) -> NextDNS.Problem? {
        do { _ = try work() } catch { return error as? NextDNS.Problem }
        return nil
    }

    // MARK: Questions

    @Test func questions() {
        let base = "https://api.nextdns.io/profiles/abc123"
        #expect(NextDNS.logURL(resolver, .init(), language: "en").absoluteString == "\(base)/logs?locale=en&limit=100")
        #expect(
            NextDNS.logURL(resolver, .init(isBlockedOnly: true, words: " Ads.Example "), language: "fr", after: "a+b/c=").absoluteString
                == "\(base)/logs?locale=fr&limit=100&cursor=a%2Bb%2Fc%3D&status=blocked&search=ads.example")
        #expect(NextDNS.streamURL(resolver, .init(), language: "en", after: nil).absoluteString == "\(base)/logs/stream?locale=en")
        #expect(NextDNS.streamURL(resolver, .init(isBlockedOnly: true), language: "en", after: "64v").absoluteString == "\(base)/logs/stream?locale=en&id=64v&status=blocked")
        #expect(NextDNS.logSettingsURL(resolver).absoluteString == "\(base)/settings/logs")
        // What was typed can't become another question.
        for odd in ["a&status=allowed", "a#b", "a?b", "../x", "é 100%", "\u{0}", "🙂"] {
            let url = NextDNS.logURL(resolver, .init(words: odd), language: "en")
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            #expect(url.path == "/profiles/abc123/logs" && url.fragment == nil && parts?.queryItems?.count == 3 && parts?.queryItems?.last?.value == odd, "\(odd)")
        }
    }

    // MARK: Pages

    private let page = """
        {"data":[
        {"timestamp":"2026-11-30T10:15:24.068Z","domain":"ads.example.com","root":"example.com","encrypted":true,"protocol":"DNS-over-HTTPS","clientIp":"192.0.2.7","status":"blocked","reasons":[{"id":"blocklist:made-up","name":"Made-up list"},{"id":"denylist"}],"device":{"id":"AAAA1","name":"My\\niPhone","model":"iPhone"}},
        {"timestamp":"2026-11-30T10:15:23Z","domain":"www.example.org","status":"default","reasons":[],"device":{"id":"__UNIDENTIFIED__"}},
        {"timestamp":"2026-11-30T10:15:22.000Z","status":"allowed","device":{"id":"AAAA2","model":"iPad"}},
        {"timestamp":"never","domain":"x.example"}, 7, null,
        {"timestamp":"2026-11-30T10:15:21.000Z","domain":7,"status":"something new","reasons":"none","device":"?"}
        ],"meta":{"pagination":{"cursor":"next"},"stream":{"id":"64vkjdhg"}}}
        """

    @Test func aPage() throws {
        let page = try NextDNS.logPage(answer(page))
        #expect(page.cursor == "next" && page.stream == "64vkjdhg" && page.lookups.count == 4)
        let first = page.lookups[0]
        #expect(first.domain == "ads.example.com" && first.verdict == .blocked && first.reasons == ["Made-up list", "denylist"] && first.device == "My iPhone")
        #expect(first.date.timeIntervalSince(page.lookups[1].date) > 1)
        #expect(page.lookups[1].verdict == .plain && page.lookups[1].device == nil)
        #expect(page.lookups[2].domain == nil && page.lookups[2].verdict == .allowed && page.lookups[2].device == "iPad")
        #expect(page.lookups[3].domain == nil && page.lookups[3].verdict == .plain)
        let empty = try NextDNS.logPage(answer(#"{"data":[],"meta":{"pagination":{"cursor":null}}}"#))
        #expect(empty.lookups.isEmpty && empty.cursor == nil && empty.stream == nil)
    }

    /// Whoever gets a device to look something up chooses the name.
    @Test func strangeNames() throws {
        let read = { (domain: String) throws -> String? in
            let row = try JSONSerialization.data(withJSONObject: ["timestamp": "2026-11-30T10:15:24.068Z", "domain": domain, "device": ["name": domain]])
            let one = NextDNS.lookup(NextDNS.Event(id: nil, data: row))
            #expect(one?.device == one?.domain && one != nil)
            return one?.domain
        }
        // Written backwards it would look like another website.
        #expect(try read("\u{202E}moc.elpmaxe\u{202C}.example") == "moc.elpmaxe.example")
        #expect(try read("a\u{0}b\u{1B}\u{2066}.example\u{200F}") == "ab.example")
        #expect(try read(" \u{0}\n\u{202E} ") == nil)
        #expect(try read("a\n\n b") == "a b")
        // One letter with thousands of marks above it.
        #expect(try read("a" + String(repeating: "\u{0301}", count: 20_000))?.unicodeScalars.count == 300)
        for fine in ["é.example", "xn--e1afmkfd.example", "👨‍👩‍👧 iPhone", "_dmarc.example", "例え.example", "%@ %d %n"] { #expect(try read(fine) == fine) }
    }

    @Test func timesInAnyForm() throws {
        let time = { (text: String) in NextDNS.lookup(NextDNS.Event(id: nil, data: Data(#"{"timestamp":"\#(text)"}"#.utf8)))?.date.timeIntervalSince1970 }
        #expect(time("2026-11-30T10:15:24Z") == 1_796_033_724)
        for text in ["2026-11-30T10:15:24.068Z", "2026-11-30T10:15:24.068123Z", "2026-11-30T10:15:24.068123456Z", "2026-11-30T05:15:24.068-05:00", "2026-11-30T10:15:24.068+00:00"] {
            #expect(abs((time(text) ?? 0) - 1_796_033_724.068) < 0.001, "\(text)")
        }
    }

    @Test func refusals() {
        #expect(problem { try NextDNS.logPage(answer(#"{"errors":[{"code":"authRequired"}]}"#, 403)) } == .wrongKey)
        #expect(problem { try NextDNS.logPage(answer(#"{"errors":[{"code":"notFound"}]}"#, 404)) } == .noProfile)
        #expect(problem { try NextDNS.logPage(answer(#"{"errors":[{"code":"rateLimit"}]}"#, 429)) } == .tooMany)
        #expect(problem { try NextDNS.logPage(answer("<html>", 429)) } == .tooMany)
        // A page of a Wi-Fi network says nothing about the key.
        #expect(problem { try NextDNS.logPage(answer("<html>", 403)) } == .other("403"))
        #expect(problem { try NextDNS.logPage(answer("<html>")) } == .other("answer"))
        #expect(problem { try NextDNS.logPage(answer(#"{"errors":[{"code":"timeout"}]}"#)) } == .other("timeout"))
        #expect(problem { try NextDNS.logSettings(answer("{}")) } == .other("answer"))
    }

    @Test func whetherItIsRecorded() throws {
        #expect(try NextDNS.logSettings(answer(#"{"data":{"enabled":true,"drop":{"ip":false,"domain":false},"retention":604800,"location":"ch"}}"#)) == .init(isOn: true, hidesDomains: false))
        #expect(try NextDNS.logSettings(answer(#"{"data":{"enabled":false}}"#)) == .init(isOn: false, hidesDomains: false))
        #expect(try NextDNS.logSettings(answer(#"{"data":{"enabled":true,"drop":{"domain":true}}}"#)) == .init(isOn: true, hidesDomains: true))
    }

    @Test func aLookupCannotBePrinted() throws {
        let one = try #require(try NextDNS.logPage(answer(page)).lookups.first)
        var dumped = ""
        dump(one, to: &dumped)
        for shown in ["\(one)", String(reflecting: one), "\([one])", dumped] { #expect(!shown.contains("example")) }
    }

    // MARK: The stream

    private func events(_ text: String) -> [NextDNS.Event] {
        var reader = NextDNS.EventReader()
        return text.utf8.compactMap { reader.read($0) }
    }

    private func event(_ id: String?, _ text: String) -> NextDNS.Event { .init(id: id, data: Data(text.utf8)) }

    @Test func theStreamInAnyForm() {
        for end in ["\n", "\r\n", "\r"] {
            let text = [": hello", "", "id: 1", "data: {\"a\":1}", "", "data:two", "data: lines", "event: x", "retry: 5", "", ":", "id", "id: 3", "", "data", "data:", "", "data: cut"].joined(separator: end)
            #expect(events(text) == [event("1", "{\"a\":1}"), event("1", "two\nlines"), event("3", "")], "\(end.utf8.count)")
        }
    }

    @Test func endlessLinesAreSkipped() {
        let long = String(repeating: "x", count: 200_000)
        #expect(events("data: \(long)\n\nid: 2\ndata: ok\n\n") == [event("2", "ok")])
        #expect(events(String(repeating: "data: \(long.prefix(60_000))\n", count: 5) + "\ndata: ok\n\n") == [event(nil, "ok")])
        #expect(events("id: \(long.prefix(600))\ndata: ok\n\n") == [event(nil, "ok")])
    }

    @Test func aLookupOutOfTheStream() {
        let one = NextDNS.lookup(event("1", #"{"timestamp":"2026-11-30T10:15:24.068Z","domain":"ads.example.com","status":"blocked","reasons":[{"id":"denylist","name":"Denylist"}]}"#))
        #expect(one?.domain == "ads.example.com" && one?.reasons == ["Denylist"])
        #expect(NextDNS.lookup(event("1", "{}")) == nil && NextDNS.lookup(event("1", "")) == nil)
    }

    // MARK: The list

    private func made(_ names: [String], _ cursor: String? = nil, _ stream: String? = nil) -> NextDNS.LogPage {
        .init(lookups: names.map { .init(date: .now, domain: $0, verdict: .plain) }, cursor: cursor, stream: stream)
    }

    @Test func newOnesAboveAndOldOnesBelow() {
        var list = LookupList()
        list.start(made(["c", "b"], "1", "s"))
        #expect(list.hasOlder && list.last == "s")
        list.add(made(["d", "e"]).lookups, last: "t")
        list.addOlder(made(["a"], nil))
        #expect(list.all.map(\.domain) == ["e", "d", "c", "b", "a"] && list.last == "t" && !list.hasOlder)
        #expect(Set(list.all.map(\.id)).count == 5)
        list.add([], last: nil)
        #expect(list.last == "t")
        // Another filter.
        list.start(made(["x"]))
        #expect(list.all.map(\.domain) == ["x"] && list.last == nil)
    }

    @Test func theSamePlaceAgainIsTheEnd() {
        var list = LookupList()
        list.start(made(["b"], "1"))
        list.addOlder(made([], "1"))
        #expect(!list.hasOlder)
    }

    @Test func itDoesNotGrowForever() {
        var list = LookupList()
        list.start(made(["old"], "1"))
        for number in 0..<30 { list.add(made((0..<50).map { "\(number).\($0)" }).lookups, last: "\(number)") }
        #expect(list.all.count == LookupList.most && list.all[0].domain == "29.49")
        // The end was cut off, so older ones would leave a gap.
        #expect(!list.hasOlder && list.cursor == nil)
    }
}

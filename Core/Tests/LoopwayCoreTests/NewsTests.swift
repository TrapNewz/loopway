import Foundation
import Testing

@testable import LoopwayCore

@Suite struct NewsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func stop(_ id: String, _ time: Double?) -> ServerNews.Stop {
        ServerNews.Stop(Server(id: id, publicKey: Made.key("s"), host: "192.0.2.1", port: 51820), time)
    }

    @Test func aQuickerCity() {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", 40), .faster, to: "us-sjc")
        let news = rule.arrives(at: stop("us-sjc-wg-001", 15), isTold: true, now: now)
        #expect(news == ServerNews(old: stop("us-lax-wg-001", 40), new: stop("us-sjc-wg-001", 15), cause: .faster))
        // Once.
        #expect(rule.arrives(at: stop("us-sjc-wg-001", 15), isTold: true, now: now) == nil)
    }

    /// Several fail on the way. Only where it came from and where it ended up counts.
    @Test func theOnesInBetweenAreNotTold() {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", 12), .silent)
        rule.leaves(stop("us-lax-wg-002", 12), .silent)
        let news = rule.arrives(at: stop("us-sea-wg-001", nil), isTold: true, now: now)
        #expect(news?.old.server.id == "us-lax-wg-001" && news?.new.server.id == "us-sea-wg-001" && news?.cause == .silent)
    }

    @Test func backWhereItWasIsNoNews() {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", 12), .silent)
        #expect(rule.arrives(at: stop("us-lax-wg-001", 12), isTold: true, now: now) == nil)
        // And what came before doesn't count for the next one.
        rule.leaves(stop("us-lax-wg-001", 30), .faster, to: "us-sjc")
        #expect(rule.arrives(at: stop("us-sjc-wg-001", 9), isTold: true, now: now)?.cause == .faster)
    }

    /// It isn't quicker anymore, or looks the same. "It was faster" would be wrong then.
    @Test(arguments: [(40.0, 55.0), (40, nil), (nil, 20), (40.4, 39.6)] as [(Double?, Double?)]) func aReasonThatIsNotTrueIsLeftOut(_ old: Double?, _ new: Double?) {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", old), .faster, to: "us-sea")
        let news = rule.arrives(at: stop("us-sea-wg-001", new), isTold: true, now: now)
        #expect(news != nil && news?.cause == nil)
    }

    /// The quicker city didn't connect. Neither the next best nor another server of the old city was
    /// what was faster several times.
    @Test(arguments: ["us-sea-wg-001", "us-lax-wg-002"]) func onlyTheQuickerCityWasFaster(_ id: String) {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", 40), .faster, to: "us-sjc")
        let news = rule.arrives(at: stop(id, 36), isTold: true, now: now)
        #expect(news?.new.server.id == id && news?.cause == nil)
    }

    /// WireGuard had ended by itself. That isn't the server's fault.
    @Test func noReasonAtAll() {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", 40), nil)
        let news = rule.arrives(at: stop("us-sjc-wg-001", 15), isTold: true, now: now)
        #expect(news != nil && news?.cause == nil)
    }

    @Test func aChoiceOfTheUserIsNoNews() {
        var rule = NewsRule()
        rule.leaves(stop("us-lax-wg-001", 12), .silent)
        rule.forget()
        #expect(rule.arrives(at: stop("ca-mtr-wg-001", 70), isTold: true, now: now) == nil)
        #expect(rule.arrives(at: stop("us-sjc-wg-001", 7), isTold: true, now: now) == nil)
    }

    /// The first lights up the screen. Those soon after it only change what it says.
    @Test func quickChangesStayQuiet() {
        var rule = NewsRule()
        func change(_ from: String, _ to: String, _ seconds: TimeInterval, isTold: Bool = true) -> Bool? {
            rule.leaves(stop(from, 20), .silent)
            return rule.arrives(at: stop(to, 30), isTold: isTold, now: now + seconds)?.isQuiet
        }
        #expect(change("us-lax-wg-001", "us-sjc-wg-001", 0) == false)
        #expect(change("us-sjc-wg-001", "us-sea-wg-001", 60) == true)
        #expect(change("us-sea-wg-001", "us-lax-wg-001", 599) == true)
        // Counted from the one that was seen, or a server that fails all the time would stay unseen.
        #expect(change("us-lax-wg-001", "us-sjc-wg-001", 601) == false)
        // Turned off: nothing, and it doesn't count as seen either.
        #expect(change("us-sjc-wg-001", "us-sea-wg-001", 2000, isTold: false) == nil)
        #expect(change("us-sea-wg-001", "us-lax-wg-001", 2010) == false)
        // The clock was put back by an hour. That must not keep everything quiet for an hour.
        #expect(change("us-lax-wg-001", "us-sjc-wg-001", 2010 - 3600) == false)
    }

    /// Nothing about it in the copy of an older version, and nobody is told then.
    @Test func olderCopiesSayNothing() throws {
        var payload = Payload(identities: [], servers: [], settings: TunnelSettings(), choice: .smart)
        let old = try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload))
        #expect(old.news == nil)
        payload.news = "fr"
        #expect(try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload)).news == "fr")
    }
}

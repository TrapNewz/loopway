import Foundation
import Testing

@testable import LoopwayCore

private let toronto = TimeZone(identifier: "America/Toronto")!
private let california = TimeZone(identifier: "America/Los_Angeles")!

@Suite struct SelectionTests {
    private let servers = Made.servers(
        "ca-mtr", "ca-tor", "ca-van", "ca-yyc", "us-nyc", "us-chi", "us-lax", "us-sjc", "us-sea", "us-mia", "us-dal", "us-atl",
        "se-sto", "de-fra", "jp-tyo", "au-syd")

    @Test func measuresWhatIsNear() {
        let east = Selection(servers: servers, zone: toronto).cities(for: .smart)
        #expect(east.count == 8)
        #expect(Set(east.prefix(3)) == ["ca-mtr", "ca-tor", "us-nyc"])
        #expect(!east.contains("us-lax") && !east.contains("jp-tyo"))
        let west = Selection(servers: servers, zone: california).cities(for: .smart)
        #expect(Set(west.prefix(2)) == ["us-lax", "us-sjc"] && west.contains("ca-van"))
    }

    @Test func staysInTheCountry() {
        let selection = Selection(servers: servers, zone: california)
        #expect(Set(selection.cities(for: .country("ca"))) == ["ca-mtr", "ca-tor", "ca-van", "ca-yyc"])
        #expect(selection.cities(for: .country("us")).allSatisfy { $0.hasPrefix("us") })
        // Even when another country is quicker.
        let queue = selection.queue(for: .country("ca"), latencies: ["us-sea": 5, "ca-van": 20, "ca-tor": 60])
        #expect(queue.allSatisfy { $0.server.country == "ca" })
        #expect(queue.first?.server.city == "ca-van" && queue.first?.reason == .quickest(milliseconds: 20, of: 2))
        #expect(selection.cities(for: .country("xx")).isEmpty && selection.queue(for: .country("xx"), latencies: [:]).isEmpty)
    }

    @Test func takesTheQuickestCityAndItsFastestServer() {
        let facts = [
            "us-lax-wg-001": ServerFacts(isActive: false, gigabits: 100), "us-lax-wg-002": ServerFacts(isActive: true, gigabits: 10),
            "us-lax-wg-003": ServerFacts(isActive: true, gigabits: 20),
        ]
        let selection = Selection(servers: servers, facts: facts, zone: california)
        let queue = selection.queue(for: .smart, latencies: ["us-lax": 11.6, "us-sjc": 14, "us-sea": 31])
        // Fast and online first, the one that is off last.
        #expect(queue.prefix(3).map(\.server.id) == ["us-lax-wg-003", "us-lax-wg-002", "us-lax-wg-001"])
        #expect(queue[0].reason == .quickest(milliseconds: 12, of: 3))
        #expect(queue[3].server.city == "us-sjc" && queue[3].reason == .instead(of: "us-lax-wg-003"))
        #expect(selection.probe(for: "us-lax")?.id == "us-lax-wg-003")
    }

    @Test func neverInventsNumbers() {
        let queue = Selection(servers: servers, zone: toronto).queue(for: .smart, latencies: [:])
        #expect(!queue.isEmpty && queue.allSatisfy { $0.reason == .nearest })
        #expect(Selection.shown(0.2) == 1)
    }

    @Test func fixedChoices() {
        let selection = Selection(servers: servers, zone: toronto)
        let city = selection.queue(for: .city("jp-tyo"), latencies: [:])
        #expect(city.count == 3 && city.allSatisfy { $0.reason == .chosenCity && $0.server.city == "jp-tyo" })
        let one = selection.queue(for: .server("us-nyc-wg-002"), latencies: [:])
        #expect(one.map(\.server.id) == ["us-nyc-wg-002", "us-nyc-wg-001", "us-nyc-wg-003"])
        #expect(one[0].reason == .chosenServer && one[1].reason == .instead(of: "us-nyc-wg-002"))
        #expect(selection.queue(for: .server("gone"), latencies: [:]).isEmpty)
    }

    @Test func seedsSpreadPeople() {
        let selection = Selection(servers: Made.servers("ca-mtr", each: 9), zone: toronto)
        let firsts = Set((1...50).map { selection.servers(in: "ca-mtr", seed: $0 * 7919).first!.id })
        #expect(firsts.count > 3)
        #expect(selection.servers(in: "ca-mtr", seed: 5) == selection.servers(in: "ca-mtr", seed: 5))
    }

    @Test func unknownCitiesStillWork() {
        let selection = Selection(servers: Made.servers("ca-mtr", "ca-zzz"), zone: toronto)
        #expect(selection.cities(for: .smart) == ["ca-mtr", "ca-zzz"])
        #expect(Places.name("ca-zzz") == "ZZZ" && Places.name("ca-mtr", french: true) == "Montréal")
        let far = Places.rough(TimeZone(identifier: "Asia/Kathmandu")!)
        #expect(abs(far.1 - 86) < 5)
    }

    @Test func choicesSurviveSaving() {
        for choice in [Choice.smart, .country("ca"), .city("us-lax"), .server("us-lax-wg-002")] {
            #expect(Choice(text: choice.text) == choice)
        }
        for text in ["", "city", "smart:x", "planet:earth"] { #expect(Choice(text: text) == nil) }
    }
}

@Suite struct SwitchRuleTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Plays rounds one minute apart and tells in which one it switched.
    private func play(_ rounds: [[String: Double]], current: String = "ca-mtr", isBusy: Bool = false) -> [Int: String] {
        var rule = SwitchRule()
        var result: [Int: String] = [:]
        for (number, latencies) in rounds.enumerated() {
            let now = start.addingTimeInterval(Double(number) * 60)
            if let city = rule.round(current: current, latencies: latencies, isBusy: isBusy, at: now) { result[number] = city }
        }
        return result
    }

    @Test func switchesAfterThreeClearRounds() {
        #expect(play([["ca-mtr": 90, "us-lax": 10]]) == [:])
        #expect(play(Array(repeating: ["ca-mtr": 90, "us-lax": 10], count: 2)) == [:])
        #expect(play(Array(repeating: ["ca-mtr": 90, "us-lax": 10], count: 3)) == [2: "us-lax"])
    }

    @Test func staysForSmallGains() {
        #expect(play(Array(repeating: ["ca-mtr": 20, "ca-tor": 8], count: 20)) == [:])
        // 16 ms sounds like something, but not on top of 150.
        #expect(play(Array(repeating: ["ca-mtr": 150, "ca-tor": 134], count: 20)) == [:])
    }

    @Test func oneBadRoundStartsOver() {
        let (good, bad) = (["ca-mtr": 90.0, "us-lax": 10], ["ca-mtr": 12.0, "us-lax": 10])
        #expect(play([good, good, bad, good, good, bad, good, good]) == [:])
        #expect(play([good, good, bad, good, good, good]) == [5: "us-lax"])
    }

    @Test func twoThatTakeTurnsDoNotCount() {
        let (a, b) = (["ca-mtr": 90.0, "us-lax": 10, "us-sjc": 12], ["ca-mtr": 90.0, "us-lax": 12, "us-sjc": 10])
        #expect(play([a, b, a, b, a, b, a, b]) == [:])
    }

    @Test func noisyNumbersDoNotMoveIt() {
        // Two cities that are really the same, with a lot of noise on both.
        var dice = Dice(state: 42)
        var rule = SwitchRule()
        var switches = 0
        for round in 0..<2000 {
            let latencies = ["ca-mtr": 30 + Double.random(in: 0...12, using: &dice), "ca-tor": 30 + Double.random(in: 0...12, using: &dice)]
            if rule.round(current: "ca-mtr", latencies: latencies, at: start.addingTimeInterval(Double(round) * 300)) != nil { switches += 1 }
        }
        #expect(switches == 0)
    }

    @Test func restsAfterASwitch() {
        var rule = SwitchRule()
        rule.switched(at: start)
        var switchedAt: Int?
        for minute in 1...20 where switchedAt == nil {
            if rule.round(current: "ca-mtr", latencies: ["ca-mtr": 90, "us-lax": 10], at: start.addingTimeInterval(Double(minute) * 60)) != nil {
                switchedAt = minute
            }
        }
        #expect(switchedAt == 10)
    }

    @Test func leavesDownloadsAlone() {
        #expect(play(Array(repeating: ["ca-mtr": 60, "us-lax": 10], count: 10), isBusy: true) == [:])
        #expect(play(Array(repeating: ["ca-mtr": 160, "us-lax": 10], count: 3), isBusy: true) == [2: "us-lax"])
    }

    @Test func quickRoundsCountOnce() {
        var rule = SwitchRule()
        for second in 0..<29 {
            #expect(rule.round(current: "ca-mtr", latencies: ["ca-mtr": 90, "us-lax": 10], at: start.addingTimeInterval(Double(second))) == nil)
        }
        #expect(rule.round(current: "ca-mtr", latencies: ["ca-mtr": 90, "us-lax": 10], at: start.addingTimeInterval(30)) == nil)
        #expect(rule.round(current: "ca-mtr", latencies: ["ca-mtr": 90, "us-lax": 10], at: start.addingTimeInterval(60)) == "us-lax")
    }

    @Test func doesNothingWithoutNumbers() {
        #expect(play(Array(repeating: ["us-lax": 10], count: 5)) == [:])
        #expect(play(Array(repeating: ["ca-mtr": 90], count: 5)) == [:])
        #expect(play(Array(repeating: [:], count: 5)) == [:])
    }
}

@Suite struct HealthRuleTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    private func shake(_ seconds: Int64) -> Int64 { 1_800_000_000 + seconds }

    @Test func givesUpOnAServerThatNeverAnswers() {
        var rule = HealthRule(at: start)
        #expect(rule.check(received: 0, sent: 148, handshake: 0, isOnline: true, at: at(1)) == .waiting)
        #expect(rule.check(received: 0, sent: 296, handshake: 0, isOnline: true, at: at(7.9)) == .waiting)
        #expect(rule.check(received: 0, sent: 444, handshake: 0, isOnline: true, at: at(11)) == .waiting)
        #expect(rule.check(received: 0, sent: 592, handshake: 0, isOnline: true, at: at(12)) == .dead)
    }

    @Test func aQuietTunnelIsHealthy() {
        // Ten minutes of nothing but keepalives, with new keys every 125 seconds or so.
        var rule = HealthRule(at: start)
        var (received, sent, last) = (Int64(92), Int64(148), Int64(1))
        for second in 1...600 {
            if second % 25 == 0 { sent += 32 }
            if second % 125 == 0 { (received, sent, last) = (received + 92, sent + 148, Int64(second)) }
            #expect(rule.check(received: received, sent: sent, handshake: shake(last), isOnline: true, at: at(Double(second))) == .healthy)
        }
    }

    @Test func noticesDataWithoutAnswer() {
        var rule = HealthRule(at: start)
        _ = rule.check(received: 5000, sent: 5000, handshake: shake(1), isOnline: true, at: at(1))
        #expect(rule.check(received: 5000, sent: 6000, handshake: shake(1), isOnline: true, at: at(2)) == .healthy)
        #expect(rule.check(received: 5000, sent: 6500, handshake: shake(1), isOnline: true, at: at(14)) == .healthy)
        #expect(rule.check(received: 5000, sent: 7000, handshake: shake(1), isOnline: true, at: at(26)) == .healthy)
        #expect(rule.check(received: 5000, sent: 8000, handshake: shake(1), isOnline: true, at: at(27)) == .dead)
    }

    @Test func anAnswerStartsOver() {
        var rule = HealthRule(at: start)
        _ = rule.check(received: 5000, sent: 5000, handshake: shake(1), isOnline: true, at: at(1))
        _ = rule.check(received: 5000, sent: 6000, handshake: shake(1), isOnline: true, at: at(2))
        _ = rule.check(received: 5032, sent: 6000, handshake: shake(1), isOnline: true, at: at(12))
        _ = rule.check(received: 5032, sent: 6000, handshake: shake(1), isOnline: true, at: at(26))
        #expect(rule.check(received: 5032, sent: 6000, handshake: shake(1), isOnline: true, at: at(40)) == .healthy)
    }

    @Test func noticesOldKeys() {
        var rule = HealthRule(at: start)
        for second in stride(from: 1.0, through: 180, by: 5) {
            #expect(rule.check(received: 92, sent: 148 + Int64(second), handshake: shake(0), isOnline: true, at: at(second)) == .healthy)
        }
        #expect(rule.check(received: 92, sent: 340, handshake: shake(0), isOnline: true, at: at(185)) == .healthy)
        #expect(rule.check(received: 92, sent: 340, handshake: shake(0), isOnline: true, at: at(192)) == .dead)
    }

    @Test func wakingUpIsNotAFailure() {
        var rule = HealthRule(at: start)
        _ = rule.check(received: 5000, sent: 5000, handshake: shake(1), isOnline: true, at: at(1))
        _ = rule.check(received: 5000, sent: 6000, handshake: shake(1), isOnline: true, at: at(6))
        // An hour of sleep. The first check comes before the new handshake.
        #expect(rule.check(received: 5000, sent: 6148, handshake: shake(1), isOnline: true, at: at(3600)) == .healthy)
        #expect(rule.check(received: 5092, sent: 6148, handshake: shake(3601), isOnline: true, at: at(3605)) == .healthy)
        // But a server that went away during that hour is noticed.
        var dead = HealthRule(at: start)
        _ = dead.check(received: 5000, sent: 5000, handshake: shake(1), isOnline: true, at: at(1))
        var verdicts: [HealthRule.Verdict] = []
        for second in stride(from: 3600, through: 3640, by: 5) {
            verdicts.append(dead.check(received: 5000, sent: Int64(5000 + (second - 3595) * 60), handshake: shake(1), isOnline: true, at: at(Double(second))))
        }
        #expect(verdicts.first == .healthy && verdicts.last == .dead)
    }

    @Test func doesNotBlameTheServerWhenOffline() {
        var rule = HealthRule(at: start)
        #expect(rule.check(received: 0, sent: 0, handshake: 0, isOnline: false, at: at(100)) == .waiting)
        #expect(rule.check(received: 0, sent: 148, handshake: 0, isOnline: true, at: at(105)) == .waiting)
        #expect(rule.check(received: 92, sent: 148, handshake: shake(106), isOnline: true, at: at(107)) == .healthy)
        #expect(rule.check(received: 92, sent: 9000, handshake: shake(106), isOnline: false, at: at(5000)) == .healthy)
        #expect(rule.check(received: 92, sent: 9000, handshake: shake(106), isOnline: true, at: at(5010)) == .healthy)
    }
}

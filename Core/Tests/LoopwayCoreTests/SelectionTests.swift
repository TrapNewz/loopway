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

/// Servers of which only the country is known, or not even that.
@Suite struct UnclearPlaceTests {
    private func server(_ name: String, _ place: String, host: String = "192.0.2.1") -> Server {
        Server(id: name, publicKey: Made.key("s"), host: host, port: 51820, place: place, name: name)
    }

    private func unknown(_ count: Int) -> [Server] {
        (0..<count).map { server("home-\($0)", Server.unknownPlace, host: "\(20 + $0 / 4).0.0.\($0)") }
    }

    @Test func theQuickestOfManyUnknownOnes() {
        let selection = Selection(servers: unknown(20), zone: toronto)
        let cities = selection.cities(for: .smart)
        #expect(cities.count == 20, "all of them, or the quickest may never be measured")
        var latencies = Dictionary(uniqueKeysWithValues: cities.map { ($0, 90.0) })
        latencies["zz-home-17"] = 8
        let queue = selection.queue(for: .smart, latencies: latencies)
        #expect(queue[0].server.id == "home-17" && queue[0].reason == .quickest(milliseconds: 8, of: 20))
        #expect(selection.queue(for: .country(Server.unknownPlace), latencies: latencies).first?.server.id == "home-17")
    }

    @Test func farTooManyComeFromDifferentNetworks() {
        let cities = Selection(servers: unknown(96), zone: toronto).cities(for: .smart)
        #expect(cities.count == Selection.mostUnknown)
        // 96 servers in 24 networks: one of each.
        #expect(Set(cities.map { Int($0.dropFirst(8))! / 4 }).count == 24)
        #expect(cities == Selection(servers: unknown(96).reversed(), zone: toronto).cities(for: .smart), "the same every time")
    }

    @Test func theyDoNotHideTheNearOnes() {
        let known = Made.servers("ca-mtr", "ca-tor", "us-nyc", "us-chi", "us-qas", "us-atl", "us-mia", "us-dal", "us-lax", "jp-tyo", each: 1)
        let selection = Selection(servers: unknown(50) + known, zone: toronto)
        #expect(Array(selection.cities(for: .smart).prefix(8)) == Selection(servers: known, zone: toronto).cities(for: .smart))
        // Nothing measured: what is known to be near goes first, and only that is called near.
        let queue = selection.queue(for: .smart, latencies: [:])
        #expect(queue[0].server.city == Selection(servers: known, zone: toronto).cities(for: .smart)[0] && queue[0].reason == .nearest)
        #expect(queue.allSatisfy { ($0.reason == .nearest) == ($0.server.country != "zz") })
        #expect(selection.queue(for: .smart, latencies: ["zz-home-0": 9, "ca-mtr": 20])[0].server.id == "home-0")
    }

    @Test func onlyTheCountry() {
        let servers = [server("Canada 1", "ca-xxx"), server("USA 1", "us-xxx"), server("Japan 1", "jp-xxx"), server("Lyon", "fr-lys"), server("home", "zz")]
        let selection = Selection(servers: servers, zone: toronto)
        #expect(selection.cities(for: .smart) == ["ca-xxx", "us-xxx", "fr-lys", "jp-xxx", "zz-home"])
        #expect(selection.cities(for: .country("ca")) == ["ca-xxx"] && selection.queue(for: .country("jp"), latencies: [:]).map(\.server.id) == ["Japan 1"])
        #expect(selection.queue(for: .smart, latencies: ["us-xxx": 30, "ca-xxx": 12])[0].server.id == "Canada 1")
        // A country isn't near or far as such.
        #expect(selection.queue(for: .smart, latencies: [:]).map(\.reason) == [.untested, .untested, .nearest, .untested, .untested])
        #expect(selection.note(for: .init(server: servers[4], reason: .untested)) == "Trying home: nothing measured, and its place isn't known")
    }

    /// In Los Angeles with eight cities in the west: a server that is only known to be in the USA
    /// could be next door, so it is measured. It takes the place of the farthest.
    @Test func aCountryCouldBeNextDoor() {
        let west = Made.servers("us-lax", "us-sjc", "us-sfo", "us-phx", "us-las", "us-slc", "us-pdx", "us-sea", "us-den", each: 1)
        let cities = Selection(servers: west + [server("USA", "us-xxx")], zone: california).cities(for: .smart)
        #expect(cities.count == 8 && cities.contains("us-xxx") && cities.contains("us-lax"))
    }

    @Test func strangeNumbersNeverWin() {
        let selection = Selection(servers: Made.servers("ca-mtr", "ca-tor", "us-nyc"), zone: toronto)
        for strange in [Double.nan, -.nan, .infinity, -.infinity, -3] {
            let queue = selection.queue(for: .smart, latencies: ["ca-mtr": strange, "ca-tor": 9])
            #expect(queue[0].server.city == "ca-tor" && queue[0].reason == .quickest(milliseconds: 9, of: 1))
            #expect(selection.queue(for: .smart, latencies: ["ca-mtr": strange])[0].reason == .nearest)
            #expect(RefreshRule.city(current: "ca-tor", latencies: ["ca-tor": 90, "ca-mtr": strange, "us-nyc": 10]) == "us-nyc")
            #expect(RefreshRule.city(current: "ca-mtr", latencies: ["ca-mtr": strange, "us-nyc": 10]) == nil)
            #expect(Selection.shown(strange) == 1)
        }
        #expect(selection.queue(for: .smart, latencies: ["ca-mtr": 0, "ca-tor": 9])[0].reason == .quickest(milliseconds: 1, of: 2))
        #expect(Selection.shown(1e300) == 99_999)
    }

    @Test func theSameNumberAlwaysChoosesTheSame() {
        let selection = Selection(servers: Made.servers("ca-mtr", "ca-tor", "us-nyc", "us-chi"), zone: toronto)
        for _ in 0..<20 { #expect(selection.queue(for: .smart, latencies: ["us-nyc": 20, "ca-tor": 20, "ca-mtr": 20, "us-chi": 20])[0].server.city == "ca-mtr") }
    }

    @Test func thePublicListIsOnlyAskedForItsOwn() {
        #expect(ServerList.isNeeded(for: Made.servers("ca-mtr") + unknown(3)))
        #expect(!ServerList.isNeeded(for: unknown(3)) && !ServerList.isNeeded(for: []))
        #expect(!ServerList.isNeeded(for: [server("us-lax-1", "us-lax")]))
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

    @Test func onlyOneChangeIsEarly() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var rule = SwitchRule()
        #expect(!rule.isEarly(at: now))
        rule.connected(at: now)
        #expect(rule.isEarly(at: now) && rule.isEarly(at: now + 179) && !rule.isEarly(at: now + 180) && !rule.isEarly(at: now - 1))
        // One change is enough. After that every city gets its time.
        rule.switched(at: now + 20)
        #expect(!rule.isEarly(at: now + 20))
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

    /// What the first iPhone showed: Portland, although Los Angeles was quicker all the time.
    private let portland: [[String: Double]] = [["us-pdx": 54, "us-lax": 37], ["us-pdx": 50, "us-lax": 36], ["us-pdx": 52, "us-lax": 30]]

    @Test func correctsABadStartSoon() {
        var rule = SwitchRule()
        rule.connected(at: start)
        #expect(rule.round(current: "us-pdx", latencies: portland[0], at: start.addingTimeInterval(5)) == nil)
        #expect(rule.isWatching && rule.wait(at: start.addingTimeInterval(5)) == SwitchRule.earlyPause)
        #expect(rule.round(current: "us-pdx", latencies: portland[1], at: start.addingTimeInterval(15)) == "us-lax")
    }

    @Test func laterTheSameNumbersAreNotEnough() {
        var rule = SwitchRule()
        rule.connected(at: start)
        for (number, latencies) in portland.enumerated() {
            #expect(rule.round(current: "us-pdx", latencies: latencies, at: start.addingTimeInterval(600 + Double(number) * 60)) == nil)
        }
    }

    @Test func oneRoundIsNeverEnough() {
        var rule = SwitchRule()
        rule.connected(at: start)
        #expect(rule.round(current: "us-pdx", latencies: ["us-pdx": 300, "us-lax": 10], at: start.addingTimeInterval(5)) == nil)
        // The same moment again is not a second look.
        #expect(rule.round(current: "us-pdx", latencies: ["us-pdx": 300, "us-lax": 10], at: start.addingTimeInterval(7)) == nil)
    }

    @Test func earlyIsOnlyOnce() {
        var rule = SwitchRule()
        rule.connected(at: start)
        _ = rule.round(current: "us-pdx", latencies: portland[0], at: start.addingTimeInterval(5))
        _ = rule.round(current: "us-pdx", latencies: portland[1], at: start.addingTimeInterval(15))
        rule.switched(at: start.addingTimeInterval(15))
        // Back again would be the jumping that the rule is there to stop.
        for second in stride(from: 25.0, through: 170, by: 10) {
            #expect(rule.round(current: "us-lax", latencies: ["us-lax": 50, "us-pdx": 30], at: start.addingTimeInterval(second)) == nil)
        }
    }

    @Test func smallGainsDoNotCountEarlyEither() {
        var rule = SwitchRule()
        rule.connected(at: start)
        for second in stride(from: 5.0, through: 170, by: 15) {
            // 7 ms, and 10 ms on top of 100.
            #expect(rule.round(current: "ca-mtr", latencies: ["ca-mtr": 20, "ca-tor": 13], at: start.addingTimeInterval(second)) == nil)
            #expect(rule.round(current: "ca-mtr", latencies: ["ca-mtr": 100, "ca-tor": 90], at: start.addingTimeInterval(second + 7)) == nil)
        }
    }

    @Test func leavesDownloadsAloneEarlyToo() {
        var rule = SwitchRule()
        rule.connected(at: start)
        for (number, latencies) in portland.enumerated() {
            #expect(rule.round(current: "us-pdx", latencies: latencies, isBusy: true, at: start.addingTimeInterval(5 + Double(number) * 10)) == nil)
        }
    }

    @Test func chanceSeldomMovesItEarly() {
        // A thousand connections, each with four rounds between two cities that are really the same.
        var dice = Dice(state: 7)
        var switches = 0
        for _ in 0..<1000 {
            var rule = SwitchRule()
            rule.connected(at: start)
            for round in 0..<4 {
                let latencies = ["ca-mtr": 30 + Double.random(in: 0...10, using: &dice), "ca-tor": 30 + Double.random(in: 0...10, using: &dice)]
                if rule.round(current: "ca-mtr", latencies: latencies, at: start.addingTimeInterval(5 + Double(round) * 10)) != nil {
                    switches += 1
                    break
                }
            }
        }
        #expect(switches < 5)
    }

    /// Whoever answered pings but let nobody in may do that for years. Whoever was gone is back.
    @Test func aCityThatWasGoneCountsAgainSooner() {
        var rule = SwitchRule()
        rule.failed("us-lax", isSilent: true, at: start)
        rule.failed("us-sjc", isSilent: false, at: start)
        let soon = start.addingTimeInterval(SwitchRule.silentDistrust)
        #expect(!rule.trusts("us-lax", at: soon.addingTimeInterval(-1)) && rule.trusts("us-lax", at: soon) && !rule.trusts("us-sjc", at: soon))
        // It takes clear numbers all the same, and it is twice as long each time.
        let numbers = ["us-sjc": 40.0, "us-lax": 15]
        let rounds = (0..<3).map { rule.round(current: "us-sjc", latencies: numbers, at: soon.addingTimeInterval(Double($0) * 40)) }
        #expect(rounds == [nil, nil, "us-lax"])
        rule.failed("us-lax", isSilent: true, at: soon)
        #expect(!rule.trusts("us-lax", at: soon.addingTimeInterval(1199)) && rule.trusts("us-lax", at: soon.addingTimeInterval(1200)))
    }

    @Test func looksAgainInTime() {
        var rule = SwitchRule()
        #expect(rule.wait(at: start) == 600)
        rule.connected(at: start)
        #expect(rule.wait(at: start.addingTimeInterval(20)) == 600)
        _ = rule.round(current: "ca-mtr", latencies: ["ca-mtr": 90, "us-lax": 10], at: start.addingTimeInterval(700))
        #expect(rule.isWatching && rule.wait(at: start.addingTimeInterval(700)) == 40)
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

    @Test func aClockThatWasPutBackDoesNotStopIt() {
        var rule = SwitchRule()
        rule.switched(at: start)
        let back = start.addingTimeInterval(-86_400)
        let rounds = (0..<20).map { rule.round(current: "ca-mtr", latencies: ["ca-mtr": 90, "us-lax": 10], at: back.addingTimeInterval(Double($0) * 60)) }
        #expect(rounds.contains("us-lax"))
    }

    @Test func strangeNumbersMoveNothing() {
        for strange in [Double.nan, .infinity, -.infinity, -1] {
            #expect(play(Array(repeating: ["ca-mtr": 90, "us-lax": strange], count: 5)) == [:])
            #expect(play(Array(repeating: ["ca-mtr": strange, "us-lax": 10], count: 5)) == [:])
            #expect(play(Array(repeating: ["ca-mtr": 90, "us-lax": 10, "us-sjc": strange], count: 3)) == [2: "us-lax"])
        }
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

    /// Some networks let handshakes through and nothing else. WireGuard shakes hands again every 16
    /// seconds then, and each answer looks like life. The numbers are from a real run.
    @Test func handshakesAloneAreNoConnection() {
        func dies(_ extra: Int64) -> Int? {
            var rule = HealthRule(at: start)
            for second in 1...120 {
                let shakes = Int64((second - 1) / 16)
                let received = 92 + shakes * (92 + extra)
                let verdict = rule.check(received: received, sent: 148 + Int64(second) * 64, handshake: shake(1 + shakes * 16), isOnline: true, at: at(Double(second)))
                if verdict == .dead { return second }
            }
            return nil
        }
        #expect(dies(0) == 33)
        // One small packet each time is an answer.
        #expect(dies(32) == nil)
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

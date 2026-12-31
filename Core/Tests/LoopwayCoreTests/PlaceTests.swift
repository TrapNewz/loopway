import Foundation
import Testing

@testable import LoopwayCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let west = "America/Los_Angeles"

private func position(_ latitude: Double, _ longitude: Double, age: TimeInterval = 0, zone: String = west) -> Position {
    Position(latitude: latitude, longitude: longitude, at: now.addingTimeInterval(-age), zone: zone)!
}

@Suite struct PositionTests {
    @Test func isOnlyRough() {
        let one = position(33.74567, -117.86783)
        #expect(one.latitude == 33.7 && one.longitude == -117.9)
        // Two places in the same town are the same.
        #expect(one == position(33.71111, -117.91111))
    }

    @Test func onlyPlacesOnEarth() {
        for (latitude, longitude) in [(90.1, 0), (-90.1, 0), (0, 180.1), (0, -180.1), (.nan, 0), (0, .infinity)] {
            #expect(Position(latitude: latitude, longitude: longitude, at: now) == nil)
        }
        let edge = position(-90, 179.99)
        #expect(edge.latitude == -90 && edge.longitude == 180)
    }

    @Test func getsOld() {
        #expect(position(33.7, -117.9, age: 6 * 86_400).isUsable(at: now, zone: west))
        #expect(!position(33.7, -117.9, age: 7 * 86_400).isUsable(at: now, zone: west))
        // A clock that was put back must not keep it forever.
        #expect(!position(33.7, -117.9, age: -8 * 86_400).isUsable(at: now, zone: west))
    }

    @Test func isFromBeforeAJourneyInAnotherTimeZone() {
        #expect(!position(45.6, -73.7, age: 60, zone: "America/Toronto").isUsable(at: now, zone: west))
    }

    @Test func isLookedUpAgainAfterAQuarterOfAnHour() {
        #expect(!position(33.7, -117.9, age: 14 * 60).isOld(at: now, zone: west))
        #expect(position(33.7, -117.9, age: 15 * 60).isOld(at: now, zone: west))
        #expect(position(33.7, -117.9, age: 60, zone: "America/Toronto").isOld(at: now, zone: west))
        #expect(position(33.7, -117.9, age: -3600).isOld(at: now, zone: west))
    }

    @Test func aWalkIsNotAJourney() {
        let home = position(33.7, -117.9)
        #expect(!position(34.0, -118.2).isFar(from: home))
        #expect(position(32.7, -117.2).isFar(from: home))
        #expect(home.isFar(from: nil))
    }

    @Test func survivesSaving() throws {
        let one = position(33.7, -117.9)
        #expect(try JSONDecoder().decode(Position.self, from: JSONEncoder().encode(one)) == one)
    }

    /// What 0.1.0 left in the extension's Keychain.
    @Test func payloadsWithoutPositionLoad() throws {
        let old = """
            {"identity":{"key":"\(Made.key("p"))","addresses":["10.99.1.2/32"],"dns":["10.64.0.1"]},
             "servers":[{"id":"us-lax-wg-001","publicKey":"\(Made.key("s"))","host":"192.0.2.1","port":51820}],
             "facts":{"us-lax-wg-001":{"isActive":true,"gigabits":10}},
             "settings":{"mode":"vpnAndLoopback","dns":{"ads":true,"trackers":false,"malware":false,"custom":[]},
                         "allowsLocalNetwork":true,"blocksWithoutVPN":false},
             "choice":{"country":{"_0":"us"}},"latencies":{"us-lax":31.5},"seed":7}
            """
        let payload = try JSONDecoder().decode(Payload.self, from: Data(old.utf8))
        #expect(payload.position == nil && payload.choice == .country("us") && payload.settings.dns.ads)
    }

    @Test func goesAlongWithThePayload() throws {
        var payload = Payload(identities: [], servers: [], settings: TunnelSettings(), choice: .smart, position: position(33.7, -117.9))
        #expect(try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload)) == payload)
        payload.position = nil
        #expect(try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(payload)).position == nil)
    }
}

@Suite struct NearestCityTests {
    private let all = placeTable.map(\.code)

    @Test func fromSantaAnaAndLaval() {
        #expect(Places.nearest(position(33.7, -117.9), among: all) == "us-lax")
        #expect(Places.nearest(position(45.6, -73.7), among: all) == "ca-mtr")
    }

    @Test func onlyWhereThereAreServers() {
        #expect(Places.nearest(position(33.7, -117.9), among: ["ca-mtr", "us-phx", "jp-tyo"]) == "us-phx")
        // Nobody knows where this one is.
        #expect(Places.nearest(position(33.7, -117.9), among: ["us-zzz"]) == nil)
        #expect(Places.nearest(position(33.7, -117.9), among: []) == nil)
    }

    /// Fiji lies on the line where 180 degrees east become 180 west.
    @Test func acrossTheDateLine() {
        for longitude in [179.9, -179.9, 180, -180] {
            #expect(Places.nearest(position(-17.7, longitude), among: ["us-lax", "nz-akl", "pe-lim"]) == "nz-akl")
        }
        #expect(abs(Places.distance((0, 179.9), (0, -179.9)) - 22.2) < 0.2)
        // In the Bering Strait, Tokyo is nearer than Los Angeles.
        #expect(Places.nearest(position(60, -179.5), among: ["us-lax", "jp-tyo"]) == "jp-tyo")
    }

    @Test func atThePoles() {
        for longitude in [-180.0, -73.7, 0, 90, 180] {
            // At a pole the longitude says nothing.
            #expect(Places.nearest(position(90, longitude), among: ["no-osl", "fi-hel", "us-lax", "au-syd"]) == "fi-hel")
            #expect(Places.nearest(position(-90, longitude), among: ["no-osl", "nz-akl", "us-lax", "za-jnb"]) == "nz-akl")
        }
    }

    @Test func theLocationWinsOverTheTimeZone() {
        let servers = Made.servers("us-lax", "us-sjc", "us-sfo", "us-phx", "us-pdx", "ca-mtr", "us-nyc")
        let zone = TimeZone(identifier: west)!
        let known = Selection(servers: servers, zone: zone, position: position(33.7, -117.9, age: 60), at: now)
        #expect(known.isLocated && known.cities(for: .smart).first == "us-lax")
        // The time zone alone puts everyone into the middle of California.
        let rough = Selection(servers: servers, zone: zone, at: now)
        #expect(!rough.isLocated && rough.cities(for: .smart).first == "us-sjc")
        // Found in Laval, and now in California.
        let before = Selection(servers: servers, zone: zone, position: position(45.6, -73.7, age: 60, zone: "America/Toronto"), at: now)
        #expect(!before.isLocated && before.cities(for: .smart) == rough.cities(for: .smart))
    }
}

@Suite struct WhyTests {
    private let servers = Made.servers("us-lax", "us-sjc", "ca-mtr")
    private func selection(_ position: Position? = nil) -> Selection {
        Selection(servers: servers, zone: TimeZone(identifier: west)!, position: position, at: now)
    }

    @Test func saysWhyAServerWasChosen() {
        let one = Made.server("us-lax-wg-001")
        let say = { (reason: Reason) in selection().note(for: .init(server: one, reason: reason)) }
        #expect(say(.chosenCity) == "Trying us-lax-wg-001: you picked this city")
        #expect(say(.chosenServer) == "Trying us-lax-wg-001: you picked this server")
        #expect(say(.quickest(milliseconds: 32, of: 8)) == "Trying us-lax-wg-001: quickest of 8, 32 ms, place from the time zone")
        #expect(say(.nearest) == "Trying us-lax-wg-001: nearest, nothing measured, place from the time zone")
        #expect(say(.instead(of: "us-sjc-wg-002")) == "Trying us-lax-wg-001: us-sjc-wg-002 didn't answer")
    }

    @Test func neverSaysWhereThePhoneIs() {
        let note = selection(position(33.7, -117.9)).note(for: .init(server: Made.server("us-lax-wg-001"), reason: .nearest))
        #expect(note.hasSuffix("place from the location"))
        #expect(!note.contains("33") && !note.contains("117"))
    }
}

@Suite struct RefreshRuleTests {
    @Test func goesToABetterCityAtOnce() {
        // The numbers of the first iPhone that ran 0.1.0.
        #expect(RefreshRule.city(current: "us-pdx", latencies: ["us-lax": 36, "us-phx": 40, "us-pdx": 50]) == "us-lax")
        #expect(RefreshRule.city(current: "us-pdx", latencies: ["us-lax": 45, "us-pdx": 50]) == "us-lax")
    }

    @Test func staysForLessThanFiveMilliseconds() {
        #expect(RefreshRule.city(current: "us-pdx", latencies: ["us-lax": 45.1, "us-pdx": 50]) == nil)
        #expect(RefreshRule.city(current: "us-lax", latencies: ["us-lax": 30, "us-pdx": 50]) == nil)
    }

    @Test func needsANumberForBoth() {
        #expect(RefreshRule.city(current: "us-pdx", latencies: ["us-lax": 10]) == nil)
        #expect(RefreshRule.city(current: "us-pdx", latencies: ["us-pdx": 90]) == nil)
        #expect(RefreshRule.city(current: "us-pdx", latencies: [:]) == nil)
    }

    @Test func measuresAtMostEveryHalfMinute() {
        #expect(MeasureRule.next(after: nil, at: now) == now)
        #expect(MeasureRule.next(after: now.addingTimeInterval(-5), at: now) == now.addingTimeInterval(25))
        #expect(MeasureRule.next(after: now.addingTimeInterval(-31), at: now) == now)
        // The clock was put back.
        #expect(MeasureRule.next(after: now.addingTimeInterval(3600), at: now) == now)
    }
}

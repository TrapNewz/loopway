import Foundation

/// Roughly where the phone is. Rounded to a tenth of a degree, about 10 kilometres: enough to
/// find the nearest cities, too little to find a house. It never leaves the phone.
public struct Position: Hashable, Codable, Sendable {
    public private(set) var latitude: Double
    public private(set) var longitude: Double
    public var date: Date
    /// The time zone it was found in. In another one, it is from before a journey.
    public var zone: String

    /// After this many seconds the time zone says as much.
    public static let longest: TimeInterval = 7 * 86_400
    /// After this many seconds it is worth another look when the app comes to the front.
    public static let fresh: TimeInterval = 900

    public init?(latitude: Double, longitude: Double, at date: Date, zone: String = TimeZone.current.identifier) {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        self.latitude = (latitude * 10).rounded() / 10
        self.longitude = (longitude * 10).rounded() / 10
        (self.date, self.zone) = (date, zone)
    }

    public func isUsable(at now: Date = .now, zone: String = TimeZone.current.identifier) -> Bool {
        // `abs`, because a clock can be put back, and then it would never get old.
        self.zone == zone && abs(now.timeIntervalSince(date)) < Self.longest
    }

    public func isOld(at now: Date = .now, zone: String = TimeZone.current.identifier) -> Bool {
        self.zone != zone || abs(now.timeIntervalSince(date)) >= Self.fresh
    }

    /// Far enough for other cities to be the quickest.
    public func isFar(from other: Position?) -> Bool {
        guard let other else { return true }
        return Places.distance((latitude, longitude), (other.latitude, other.longitude)) >= 100
    }
}

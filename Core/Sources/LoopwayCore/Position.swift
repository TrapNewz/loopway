import Foundation

/// Roughly where the phone is. Rounded to a tenth of a degree, about 10 kilometres: enough to
/// find the nearest cities, too little to find a house. It never leaves the phone.
public struct Position: Hashable, Codable, Sendable {
    public private(set) var latitude: Double
    public private(set) var longitude: Double
    public var date: Date
    /// The time zone it was found in. In another one, it is from before a journey.
    public var zone: String

    /// After this many seconds the time zone says as much. Long, because whoever allowed it only
    /// once isn't asked again, and most people stay where they are.
    public static let longest: TimeInterval = 90 * 86_400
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

/// When iOS's question about the location may come up.
public enum AskRule {
    public enum Reason: CaseIterable, Sendable {
        /// The user tapped something that says what it is for.
        case tapped
        case connecting
        /// The app was opened, the network changed, a mode was chosen and so on.
        case other
    }

    /// By itself Loopway asks once in its life. iOS forgets "Allow Once" as soon as the app is left,
    /// and then says that it was never asked. So Loopway remembers it by itself, whatever the answer was.
    public static func asks(_ reason: Reason, hasAsked: Bool, hasPlace: Bool) -> Bool {
        switch reason {
        case .tapped: true
        case .connecting: !hasAsked && !hasPlace
        case .other: false
        }
    }
}

import Foundation

public struct Place: Hashable, Sendable {
    public var code: String
    public var english: String
    public var french: String
    /// A state, like `CA`, or nothing.
    public var region: String
    public var latitude: Double
    public var longitude: Double

    init(_ code: String, _ english: String, _ french: String, _ region: String, _ latitude: Double, _ longitude: Double) {
        (self.code, self.english, self.french, self.region) = (code, english, french, region)
        (self.latitude, self.longitude) = (latitude, longitude)
    }
}

public enum Places {
    private static let all = Dictionary(uniqueKeysWithValues: placeTable.map { ($0.code, $0) })

    public static func place(_ city: String) -> Place? { all[city] }

    /// A city Mullvad opened after this version was made is called by its code.
    public static func name(_ city: String, french: Bool = false) -> String {
        guard let place = all[city] else { return city.split(separator: "-").last.map { $0.uppercased() } ?? city }
        return french ? place.french : place.english
    }

    /// Kilometres as the crow flies.
    public static func distance(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let radians = Double.pi / 180
        let (lat1, lat2) = (a.0 * radians, b.0 * radians)
        let (dLat, dLon) = (lat2 - lat1, (b.1 - a.1) * radians)
        let part = pow(sin(dLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(dLon / 2), 2)
        return 12742 * asin(min(1, part.squareRoot()))
    }

    /// Worked out here. Asking iOS for the name of a place would send the place to Apple.
    public static func nearest(_ position: Position, among cities: some Sequence<String>) -> String? {
        let here = (position.latitude, position.longitude)
        return cities.compactMap { all[$0] }
            .map { (distance(here, ($0.latitude, $0.longitude)), $0.code) }
            .min { $0 < $1 }?.1
    }

    /// Roughly where the phone is, read from its time zone. No location permission is
    /// needed for that, and it only decides which cities are worth measuring.
    public static func rough(_ zone: TimeZone) -> (Double, Double) {
        if let known = zones[zone.identifier] { return known }
        // 15 degrees an hour. North America and Europe are around 40 to 50 north.
        let hours = Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: 1_767_225_600))) / 3600
        let south = ["Australia/", "Antarctica/"].contains { zone.identifier.hasPrefix($0) }
        return (south ? -33 : 42, max(-180, min(180, hours * 15)))
    }

    private static let zones: [String: (Double, Double)] = [
        "America/St_Johns": (47.6, -52.7), "America/Halifax": (44.6, -63.6), "America/Glace_Bay": (46.2, -60.0),
        "America/Moncton": (46.1, -64.8), "America/Montreal": (45.5, -73.6), "America/Toronto": (44.4, -76.5),
        "America/Nipigon": (49.0, -88.3), "America/Thunder_Bay": (48.4, -89.2), "America/Winnipeg": (49.9, -97.1),
        "America/Regina": (50.4, -104.6), "America/Edmonton": (52.3, -113.8), "America/Calgary": (51.0, -114.1),
        "America/Vancouver": (49.3, -123.1), "America/Whitehorse": (60.7, -135.1), "America/Yellowknife": (62.5, -114.4),
        "America/Iqaluit": (63.7, -68.5), "America/New_York": (39.5, -76.5), "America/Detroit": (42.3, -83.0),
        "America/Indiana/Indianapolis": (39.8, -86.2), "America/Kentucky/Louisville": (38.3, -85.8),
        "America/Chicago": (37.5, -92.0), "America/Denver": (39.7, -105.0), "America/Boise": (43.6, -116.2),
        "America/Phoenix": (33.4, -112.1), "America/Los_Angeles": (37.5, -120.5), "America/Anchorage": (61.2, -149.9),
        "Pacific/Honolulu": (21.3, -157.9), "America/Mexico_City": (19.4, -99.1), "America/Tijuana": (32.5, -117.0),
        "America/Cancun": (21.2, -86.8), "America/Bogota": (4.7, -74.1), "America/Lima": (-12.0, -77.0),
        "America/Santiago": (-33.4, -70.7), "America/Sao_Paulo": (-23.5, -46.6), "America/Argentina/Buenos_Aires": (-34.6, -58.4),
        "Europe/London": (52.5, -1.5), "Europe/Dublin": (53.3, -6.3), "Europe/Lisbon": (38.7, -9.1),
        "Europe/Madrid": (40.4, -3.7), "Europe/Paris": (47.5, 2.5), "Europe/Brussels": (50.8, 4.4),
        "Europe/Amsterdam": (52.4, 4.9), "Europe/Berlin": (51.0, 10.0), "Europe/Zurich": (47.4, 8.5),
        "Europe/Vienna": (48.2, 16.4), "Europe/Rome": (42.5, 12.0), "Europe/Copenhagen": (55.7, 12.6),
        "Europe/Oslo": (59.9, 10.8), "Europe/Stockholm": (59.3, 18.1), "Europe/Helsinki": (60.2, 24.9),
        "Europe/Warsaw": (52.2, 21.0), "Europe/Prague": (50.1, 14.4), "Europe/Budapest": (47.5, 19.0),
        "Europe/Athens": (38.0, 23.7), "Europe/Bucharest": (44.4, 26.1), "Europe/Istanbul": (41.0, 29.0),
        "Europe/Kyiv": (50.5, 30.5), "Asia/Jerusalem": (32.0, 34.8), "Asia/Dubai": (25.2, 55.3),
        "Asia/Kolkata": (21.0, 78.0), "Asia/Bangkok": (13.8, 100.5), "Asia/Singapore": (1.3, 103.9),
        "Asia/Hong_Kong": (22.3, 114.2), "Asia/Shanghai": (31.2, 121.5), "Asia/Tokyo": (35.7, 139.7),
        "Asia/Manila": (14.6, 121.0), "Africa/Johannesburg": (-26.2, 28.0), "Africa/Lagos": (6.5, 3.4),
        "Pacific/Auckland": (-36.8, 174.8), "Australia/Sydney": (-33.9, 151.2), "Australia/Melbourne": (-37.8, 145.0),
        "Australia/Brisbane": (-27.5, 153.0), "Australia/Adelaide": (-34.9, 138.6), "Australia/Perth": (-32.0, 115.9),
    ]
}

#if targetEnvironment(simulator)
    import Foundation
    import LoopwayCore

    /// Made-up numbers for the simulator, the same every time. NextDNS is never asked there.
    enum NextDNSDemo {
        static let profiles = [
            NextDNS.Profile(id: "abc123", name: "Home", fingerprint: "fp0123456789abcdef"),
            NextDNS.Profile(id: "abc124", name: "Travel"),
        ]

        /// Lookups for each hour of a day, from midnight on.
        private static let hours = [38, 21, 14, 9, 12, 26, 74, 131, 158, 142, 127, 119, 166, 151, 133, 128, 147, 189, 231, 264, 287, 241, 163, 87]

        static func dashboard(_ range: NextDNS.Range) -> NextDNS.Dashboard {
            var board = NextDNS.Dashboard(range: range)
            let calendar = Calendar.current
            let unit: Calendar.Component = range == .day ? .hour : .day
            let count = range == .day ? 24 : range == .week ? 7 : 30
            let now = calendar.dateInterval(of: unit, for: .now)?.start ?? .now
            board.slots = (0..<count).compactMap { place in
                guard let start = calendar.date(byAdding: unit, value: place + 1 - count, to: now) else { return nil }
                let hour = calendar.component(.hour, from: start)
                let total = range == .day ? hours[hour] : 2200 + (place * 733) % 1300
                return NextDNS.Slot(start: start, total: total, blocked: total * (11 + place % 7) / 100)
            }
            board.total = board.slots.reduce(0) { $0 + $1.total }
            board.blocked = board.slots.reduce(0) { $0 + $1.blocked }
            board.encrypted = 0.97
            let part = { (percent: Int, of: Int) in max(1, of * percent / 100) }
            board.topDomains = [("example.com", 14), ("icloud.example", 11), ("video.example", 9), ("news.example", 6), ("weather.example", 4)]
                .map { NextDNS.Count(id: $0.0, name: $0.0, queries: part($0.1, board.total)) }
            board.topBlocked = [("ads.example.net", 31), ("metrics.example.com", 22), ("tracker.example.org", 17), ("pixel.example.net", 9), ("stats.example.com", 6)]
                .map { NextDNS.Count(id: $0.0, name: $0.0, queries: part($0.1, board.blocked)) }
            board.reasons = [("blocklist:nextdns-recommended", "NextDNS Ads & Trackers Blocklist", 78), ("native-tracking", "Native Tracking Protection", 15), ("denylist", "Denylist", 7)]
                .map { NextDNS.Count(id: $0.0, name: $0.1, queries: part($0.2, board.blocked)) }
            board.devices = [("AAAA1", "iPhone", 64), ("AAAA2", "iPad", 23), (NextDNS.unidentified, "?", 13)]
                .map { NextDNS.Count(id: $0.0, name: $0.1, queries: part($0.2, board.total)) }
            return board
        }
    }
#endif

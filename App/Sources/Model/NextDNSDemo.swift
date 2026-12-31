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

        /// Made-up lookups, newest first, a few seconds from one to the next.
        static func lookups(_ filter: NextDNS.LogFilter, count: Int = 60, until now: Date = .now) -> [NextDNS.Lookup] {
            (0..<count).map { lookup($0, at: now.addingTimeInterval(Double(-7 * $0 - $0 * $0 % 5))) }.filter { fits($0, filter) }
        }

        static func lookup(_ number: Int, at date: Date) -> NextDNS.Lookup {
            let one = log[number % log.count]
            return NextDNS.Lookup(date: date, domain: one.0, verdict: one.1, reasons: one.2.map { [$0] } ?? [], device: number % 7 == 3 ? "iPad" : "iPhone")
        }

        /// As the stream would bring it.
        static func event(_ lookup: NextDNS.Lookup) -> Data? {
            let status = switch lookup.verdict { case .plain: "default" case .blocked: "blocked" case .allowed: "allowed" case .rewritten: "rewritten" case .failed: "error" }
            let row: [String: Any] = [
                "timestamp": lookup.date.formatted(.iso8601), "domain": lookup.domain ?? "", "status": status,
                "reasons": lookup.reasons.map { ["id": $0, "name": $0] }, "device": ["id": "AAAA1", "name": lookup.device ?? ""],
            ]
            return try? JSONSerialization.data(withJSONObject: row)
        }

        static func fits(_ lookup: NextDNS.Lookup, _ filter: NextDNS.LogFilter) -> Bool {
            let words = filter.words.trimmingCharacters(in: .whitespaces).lowercased()
            return (!filter.isBlockedOnly || lookup.verdict == .blocked) && (words.isEmpty || lookup.domain?.contains(words) == true)
        }

        private static let log: [(String, NextDNS.Lookup.Verdict, String?)] = [
            ("www.example.com", .plain, nil), ("ads.example.net", .blocked, "NextDNS Ads & Trackers Blocklist"), ("mail.example.org", .plain, nil),
            ("metrics.example.com", .blocked, "Native Tracking Protection"), ("cdn.video.example", .plain, nil), ("shop.example", .allowed, "Allowlist"),
            ("a-very-long-name-that-does-not-fit-on-one-line.images.weather.example", .plain, nil), ("tracker.example.org", .blocked, "Denylist"),
            ("nas.home.example", .rewritten, "Rewrites"), ("old.example.net", .failed, nil), ("news.example", .plain, nil),
        ]
    }
#endif

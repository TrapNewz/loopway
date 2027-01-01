#if targetEnvironment(simulator)
    import CryptoKit
    import Foundation
    import LoopwayCore

    /// Pretends to be a VPN. The simulator can't run a real one, so every screen and every
    /// picture there shows this. It isn't part of the app for the iPhone.
    @MainActor
    final class DemoTunnel: Tunnel {
        private(set) var state = TunnelState.off
        private(set) var isInstalled = false
        var changed: () -> Void = {}

        private var payload: Payload?
        private var status: Status?
        /// What it is while connected, with all numbers.
        private var finished: Status?
        private var work: Task<Void, Never>?
        private(set) var log = LogBook()

        func load() async {}

        func note(_ text: String, isError: Bool) { log.add(text, isError: isError) }

        func install(_ settings: TunnelSettings, _ auto: AutoConnect) async throws {
            isInstalled = true
            changed()
        }

        /// How long things take. Pictures don't want to wait.
        var pace = 1.0
        var isStuck = false

        func start(_ payload: Payload, _ auto: AutoConnect) async throws {
            isInstalled = true
            self.payload = payload
            state = .on
            log.add("Demo: nothing here is real")
            connect(since: .now)
        }

        /// Starts in the middle, for pictures.
        func begin(_ payload: Payload, since: Date) {
            (isInstalled, state, self.payload) = (true, .on, payload)
            pace = 0
            log.add("Demo: nothing here is real", at: since)
            connect(since: since)
        }

        private func connect(since: Date) {
            guard let payload else { return }
            work?.cancel()
            guard payload.settings.mode.hasVPN else {
                status = Status(phase: .connected, mode: payload.settings.mode, since: since, turned: payload.settings.mode.hasLoopback ? 214 : 0)
                changed()
                return
            }
            // Los Angeles, wherever the Mac is that takes the pictures.
            let zone = payload.position == nil ? TimeZone(identifier: "America/Los_Angeles")! : .current
            let selection = Selection(servers: payload.servers, facts: payload.facts, zone: zone, position: payload.position)
            let latencies = Demo.latencies.filter { selection.cities(for: payload.choice).contains($0.key) }
            guard let first = selection.queue(for: payload.choice, latencies: latencies).first else { return }
            var next = Status(phase: .choosing, mode: payload.settings.mode, latencies: latencies)
            let finished = Status(
                phase: .connected, mode: payload.settings.mode, server: first.server.id, reason: first.reason,
                latency: Demo.latencies[first.server.city], since: since, latencies: latencies, turned: 214)
            self.finished = finished
            if pace == 0, !isStuck {
                status = finished
                log.add("Measured " + latencies.sorted { $0.value < $1.value }.map { "\($0.key) \(Selection.shown($0.value)) ms" }.joined(separator: ", "), at: since)
                log.add(selection.note(for: first), at: since)
                log.add("Handshake received, key \(Demo.key("log"))", at: since.addingTimeInterval(0.2))
                log.add("Connected to \(first.server.id)", at: since.addingTimeInterval(0.3))
                changed()
                return
            }
            status = next
            changed()
            guard !isStuck else { return }
            work = Task {
                try? await Task.sleep(for: .seconds(0.9 * pace))
                guard !Task.isCancelled else { return }
                (next.phase, next.server, next.reason) = (.connecting, first.server.id, first.reason)
                status = next
                log.add(selection.note(for: first))
                changed()
                try? await Task.sleep(for: .seconds(1.1 * pace))
                guard !Task.isCancelled else { return }
                status = finished
                status?.since = .now
                log.add("Connected to \(first.server.id)")
                changed()
            }
        }

        /// The numbers go, and a moment later new ones are there. The server stays, because
        /// here the best one is always the same.
        private func measureAgain() {
            status?.latencies = [:]
            status?.latency = nil
            log.add("Looked again")
            changed()
            work?.cancel()
            work = Task {
                try? await Task.sleep(for: .seconds(0.9))
                guard !Task.isCancelled else { return }
                status?.latencies = finished?.latencies ?? [:]
                status?.latency = finished?.latency
                changed()
            }
        }

        func stop() async {
            work?.cancel()
            (state, status) = (.off, nil)
            changed()
        }

        func send(_ request: Request) async -> Answer? {
            guard state == .on else { return nil }
            switch request {
            case .status: return status.map(Answer.status)
            case .log: return .log([])
            case .apply(let new):
                let old = payload
                payload = new
                if old?.choice != new.choice || old?.servers != new.servers || old?.settings.mode.way != new.settings.mode.way {
                    connect(since: .now)
                } else {
                    status?.mode = new.settings.mode
                }
                return .done
            case .refresh(let new):
                let old = payload
                payload = new
                guard old?.choice == new.choice, old?.settings.mode.hasVPN == new.settings.mode.hasVPN, status?.phase == .connected else {
                    connect(since: .now)
                    return .done
                }
                measureAgain()
                return .done
            case .measure, .forget: return .done
            }
        }

        func lastProblem() async -> String? { nil }

        func remove() async throws {
            await stop()
            isInstalled = false
            changed()
        }
    }

    /// Made-up servers with real city names. The addresses are ones reserved for examples.
    enum Demo {
        static let latencies: [String: Double] = [
            "us-lax": 12, "us-sjc": 19, "us-phx": 24, "us-sea": 33, "us-slc": 28, "us-den": 36, "ca-van": 37, "us-dal": 41,
            "ca-yyc": 44, "ca-tor": 63, "ca-mtr": 71, "us-chi": 55, "us-nyc": 68,
        ]

        static func key(_ text: String) -> String { Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString() }

        static let made: Import = {
            let cities = [
                "ca-mtr", "ca-tor", "ca-van", "ca-yyc", "us-atl", "us-chi", "us-dal", "us-den", "us-lax", "us-mia", "us-nyc", "us-phx",
                "us-sea", "us-sjc", "us-slc", "fr-par", "fr-mrs", "gb-lon", "de-fra", "ch-zrh", "nl-ams", "se-sto", "jp-tyo", "au-syd",
            ]
            let servers = cities.enumerated().flatMap { place, city in
                (1...(3 + place % 4)).map { number in
                    let id = "\(city)-wg-\(String(format: "%03d", number))"
                    return Server(id: id, publicKey: key(id), host: "192.0.2.\(place * 6 + number)", port: 51820, file: "servers.zip")
                }
            }
            return Import(
                identities: [Identity(key: SecretKey(base64: key("demo"))!, addresses: ["10.99.1.2/32"], dns: ["10.64.0.1"])], servers: servers)
        }()

        /// From a file with other names: some with a city, some with a country, most with neither.
        static let configuration = unplaced(12, left: [
            Import.Left(.servers("vmess"), count: 3), Import.Left(.servers("trojan"), count: 1), Import.Left(.rules, count: 312),
            Import.Left(.groups, count: 6),
        ])

        /// From a provider whose servers want a login.
        static let openVPN: Import = {
            let servers = [("nl-ams", "Amsterdam"), ("ch-zrh", "Zurich"), ("ca-mtr", "Montreal")].enumerated().map { place, one in
                var server = Server(
                    id: "\(one.1.lowercased())-openvpn", publicKey: "", host: "203.0.113.\(place + 1)", port: 1194, identity: 0, place: one.0, name: one.1, file: "openvpn.zip")
                server.lines = "remote %address% 1194 udp"
                return server
            }
            return Import(identities: [Identity(openVPN: OpenVPN(text: "client\n", wantsLogin: true))], servers: servers)
        }()

        private static func unplaced(_ count: Int, left: [Import.Left] = []) -> Import {
            let known = [("ca-tor", "Toronto 01"), ("ca-xxx", "Canada 01"), ("ca-xxx", "Canada 02"), ("de-xxx", "Germany 01")]
            let all = known + (1...count).map { ("zz", "Relay \(String(format: "%02d", $0))") }
            let servers = all.enumerated().map { number, one in
                let id = one.1.lowercased().replacing(" ", with: "-")
                return Server(
                    id: id, publicKey: key(id), host: "198.51.100.\(number % 250 + 1)", port: 51820, identity: 0, place: one.0, name: one.1, file: "home.yaml")
            }
            return Import(identities: [Identity(key: SecretKey(base64: key("configuration"))!, addresses: ["10.98.1.2/32"], dns: [])], servers: servers, left: left)
        }

        /// `-servers mixed` has both files, `configuration` only that one, `many` hundreds of servers without a place, `openvpn` one that
        /// wants a login, `login` the same with one, `old` what
        /// was imported before files had names, `files` a file for each server, `none` nothing.
        static func servers(_ name: String?) -> Import? {
            switch name {
            case "none": return nil
            case "configuration": return configuration
            case "mixed": return configuration.added(to: made)
            case "openvpn": return openVPN
            case "login": return openVPN.with(OpenVPN.Login(user: "made.up", password: "x"), forFile: "openvpn.zip").added(to: made)
            case "many": return unplaced(600).added(to: made)
            case "old", "files":
                var all = made
                for place in all.servers.indices { all.servers[place].file = name == "old" ? nil : "\(all.servers[place].id).conf" }
                return all
            default: return made
            }
        }

        /// `-profiles many` or `long`: more of them, or ones with long names.
        static func profiles(_ name: String?, files: [String?], _ settings: TunnelSettings) -> Profiles {
            var all = Profiles(files: files, mode: settings.mode, dns: settings.dns, choice: .smart)
            // What the app itself keeps has the same name, and would come here without the argument.
            guard let name, ["many", "long"].contains(name), let first = files.first else { return all }
            let names = name == "long"
                ? ["At the cabin by the lake, with only the servers in Montreal", "Work"]
                : ["Home", "Work", "Travel", "Montreal", "Streaming", "School", "Cabin", "Tablet", "Parents", "Test"]
            all.current.name = name == "long" ? "My own server at home, for when I travel" : nil
            for name in names { all.put(Profile(name: name, files: [first])) }
            all.put(Profile(mode: .dnsOnly, dns: DNSChoice(server: .known(.quad9))))
            return all
        }

        static let facts = Dictionary(
            uniqueKeysWithValues: made.servers.map { ($0.id, ServerFacts(isActive: $0.number != "003", gigabits: $0.number == "002" ? 20 : 10)) })
    }
#endif

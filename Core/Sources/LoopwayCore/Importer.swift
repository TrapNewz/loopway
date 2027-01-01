import Foundation

/// Turns files of any kind, also in a zip, into servers.
public struct Import: Equatable, Sendable {
    public enum Problem: Error, Equatable, Sendable {
        /// Nothing in there looked like a file with servers.
        case nothingFound
        case notAZip, damaged, locked, tooLarge
        /// Servers or files were found, but none that Loopway can use. All of them are told.
        case nothingUsable([Left])
        case unreadable(String, ConfReader.Problem)
    }

    /// Never empty. `Server.identity` points in here.
    public var identities: [Identity]
    public var servers: [Server]
    /// What was found and couldn't be used. The user is told all of it.
    public var left: [Left]
    /// What the files were, if all that could be used came from one kind.
    public var kind: Kind?
    /// A file wants the loopback. Whoever imports it is told, and can turn it off.
    public var asksForLoopback = false

    public init(identities: [Identity], servers: [Server], left: [Left] = [], kind: Kind? = nil, asksForLoopback: Bool = false) {
        (self.identities, self.servers, self.left, self.kind, self.asksForLoopback) = (identities, servers, left, kind, asksForLoopback)
    }

    public func identity(of server: Server) -> Identity? {
        let place = server.identity ?? 0
        return identities.indices.contains(place) ? identities[place] : nil
    }

    /// Something in a file that Loopway can't use, and how often.
    public struct Left: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// A file that couldn't be read.
            case file(ConfReader.Problem)
            /// Servers of another kind, by the word the file uses, like "vmess".
            case servers(String)
            /// Servers with something our WireGuard can't do.
            case special
            /// Rules for single websites or apps. Everything goes through one server here.
            case rules
            /// Groups of servers. Smart does what they are for.
            case groups
            /// Other addresses than ours that should come back to the phone.
            case loopbacks
            /// Lists the file wants to load from the internet.
            case downloads
            /// The file's own DNS settings, or a part of them. DNS is chosen in Loopway.
            case dns
        }

        public var kind: Kind
        public var count: Int
        /// The name of the first one, if that helps.
        public var name: String?

        public init(_ kind: Kind, count: Int = 1, name: String? = nil) { (self.kind, self.count, self.name) = (kind, count, name) }
    }

    /// What a file is, read from what is in it and not from its name.
    public enum Kind: String, CaseIterable, Sendable { case wireGuard, configuration, openVPN }

    public static func read(_ files: [(name: String, data: Data)]) throws(Problem) -> Import {
        var basket = Basket()
        // Those that were chosen together can belong together.
        for file in files { basket.keep(file.name, file.data) }
        for file in files {
            if ZipReader.looksLikeZip(file.data) { basket.unpack(file) } else { basket.add(file.name, file.data, from: file.name) }
        }
        return try basket.result()
    }

    /// Adds to what is there. A server that comes back replaces the old one. If it comes back with
    /// another key, the user made a new one, and what is left of the old one can't connect anymore.
    public func added(to old: Import?) -> Import {
        guard let old else { return self }
        return withLogins(of: old.identities).beside(old).joined(to: old)
    }

    /// The same file once more, without what was typed for it. Nobody should have to type it again.
    func withLogins(of old: [Identity]) -> Import {
        var new = self
        let known = Dictionary(old.compactMap { one in one.openVPN?.login.map { (one.key, $0) } }) { $1 }
        for place in identities.indices where identities[place].openVPN?.login == nil { new.identities[place].openVPN?.login = known[identities[place].key] }
        return new
    }

    /// What the servers of a file want to know from the user, if they are ones for OpenVPN. One that
    /// still misses something comes first.
    public func openVPN(ofFile file: String?) -> OpenVPN? {
        let all = places(ofFile: file).compactMap { identities[$0].openVPN }
        return all.first(where: \.needsLogin) ?? all.first { $0.wantsLogin || $0.wantsKeyPassword }
    }

    /// With what the user typed for the servers of one file. Others that came from the same provider
    /// and share its secret get it as well.
    public func with(_ login: OpenVPN.Login, forFile file: String?) -> Import { with(login, for: keys(ofFile: file)) }

    /// What the servers of a file are told apart by, if they are ones for OpenVPN.
    func keys(ofFile file: String?) -> Set<SecretKey> { Set(places(ofFile: file).filter { identities[$0].openVPN != nil }.map { identities[$0].key }) }

    func with(_ login: OpenVPN.Login, for keys: Set<SecretKey>) -> Import {
        var new = self
        let places = identities.indices.filter { identities[$0].openVPN != nil && keys.contains(identities[$0].key) }
        guard !places.isEmpty else { return self }
        for place in places { new.identities[place].openVPN?.login = login }
        // Two could have become one.
        return Self.packed(servers.map { ($0, new.identity(of: $0)) }, left: left) ?? new
    }

    private func places(ofFile file: String?) -> [Int] {
        Set(servers.filter { $0.file == file }.map { $0.identity ?? 0 }).filter(identities.indices.contains).sorted()
    }

    /// Two providers may both call a server "US 1". Then the new one gets another ID, or it would
    /// push the old one out. A name like `ca-mtr-wg-301` exists only once.
    private func beside(_ old: Import) -> Import {
        let theirs = Dictionary(old.servers.map { ($0.id, $0) }) { $1 }
        var taken = Set(servers.map(\.id))
        var numbers: [String: Int] = [:]
        var new = self
        // One that got a number the last time keeps it, or it would be there twice.
        let known = Dictionary(old.servers.map { (old.whole($0), $0.id) }) { first, _ in first }
        for (place, server) in servers.enumerated() where server.place != nil || server.name != nil {
            let isFree = { (id: String) -> Bool in
                guard let other = theirs[id] else { return true }
                return other.isSame(as: server) || old.identity(of: other)?.key == identity(of: server)?.key
            }
            if let id = known[whole(server)], id.hasPrefix("\(server.id)-"), !taken.contains(id) {
                taken.insert(id)
                new.servers[place].id = id
                continue
            }
            if isFree(server.id) { continue }
            var id = server.id
            repeat {
                numbers[server.id, default: 1] += 1
                id = "\(server.id)-\(numbers[server.id] ?? 0)"
            } while taken.contains(id) || !isFree(id)
            taken.insert(id)
            new.servers[place].id = id
        }
        return new
    }

    /// All that makes a server what it is, without its ID and its file.
    func whole(_ server: Server) -> [String?] {
        let identity = identity(of: server)
        return [server.name, server.publicKey, server.host, String(server.port), server.lines, identity?.key.base64] + (identity?.addresses ?? [])
    }

    private func joined(to old: Import) -> Import {
        let mine = Dictionary(servers.map { ($0.id, $0) }) { $1 }
        // By key and not by identity: the same phone may share another second secret with each server.
        var renewed: Set<SecretKey> = []
        for server in old.servers {
            // One that is only called the same says nothing about the key of the others.
            // And what an OpenVPN file says may change for one server alone.
            guard let new = mine[server.id], new.publicKey == server.publicKey || new.host == server.host,
                let was = old.identity(of: server), was.openVPN == nil, identity(of: new)?.key != was.key
            else { continue }
            renewed.insert(was.key)
        }
        let kept = old.servers.filter { server in mine[server.id] == nil && old.identity(of: server).map { !renewed.contains($0.key) } == true }
        return Self.packed(kept.map { ($0, old.identity(of: $0)) } + servers.map { ($0, identity(of: $0)) }, left: left) ?? self
    }

    /// Without the servers of one file, or nothing if none is left.
    public func without(file: String?) -> Import? {
        Self.packed(servers.filter { $0.file != file }.map { ($0, identity(of: $0)) }, left: [])
    }

    /// Only the identities that are used, each once.
    static func packed(_ all: [(Server, Identity?)], left: [Left], isSorted: Bool = true) -> Import? {
        var places: [Identity: Int] = [:]
        var identities: [Identity] = []
        var servers: [Server] = []
        for (server, identity) in all {
            guard let identity else { continue }
            let place = places[identity] ?? identities.count
            if place == identities.count {
                identities.append(identity)
                places[identity] = place
            }
            var server = server
            server.identity = place
            servers.append(server)
        }
        guard !servers.isEmpty else { return nil }
        return Import(identities: identities, servers: isSorted ? servers.sorted { $0.id < $1.id } : servers, left: left)
    }
}

extension Server {
    /// Whether both are one machine, whatever they are called.
    fileprivate func isSame(as other: Server) -> Bool { publicKey == other.publicKey && host == other.host }
}

/// What was found so far, in all the files of one import. One that can't be used never stops the others.
private struct Basket {
    private var servers: [String: Server] = [:]
    private var identities: [Identity] = []
    private var places: [Identity: Int] = [:]
    private var left: [Import.Left] = []
    /// The number to try next for a name that several servers have.
    private var numbers: [String: Int] = [:]
    /// Every server under the name it came with, to know one that comes again.
    private var seen: Set<Twin> = []
    private struct Twin: Hashable {
        var id, publicKey, host: String
        var port: UInt16
        var lines: String?
        var identity: Int
    }
    /// The first zip or profile that couldn't be read at all.
    private var problem: Import.Problem?
    private var kinds: Set<Import.Kind> = []
    /// The kinds that servers came from.
    private var useful: Set<Import.Kind> = []
    private var asksForLoopback = false
    /// Keys and certificates that stand in files of their own: those that were chosen, and those of
    /// the zip that is being read. Another zip may have others with the same names.
    private var parts = Parts()
    private var packed = Parts()
    /// Those that no other file asked for.
    private var spare: [String] = []

    private struct Parts {
        /// By the folders and the name.
        private var all: [[String]: String] = [:]
        private var named: [String: Set<String>] = [:]

        mutating func add(_ name: String, _ data: Data, in folder: String) {
            guard data.count <= 64 << 10, let text = FileKind.text(of: data), FileKind.of(text) == .part else { return }
            all[Self.steps(folder) + [name.lowercased()]] = text
            named[name.lowercased(), default: []].insert(text)
        }

        /// What a file in `folder` means with `path`.
        func find(_ path: String, from folder: String) -> String? {
            var way = Self.steps(path)
            guard let name = way.popLast() else { return nil }
            var here = Self.steps(folder)
            var there = here
            for step in way where step != "." { if step == ".." { _ = there.popLast() } else { there.append(step) } }
            if let text = all[there + [name]] { return text }
            // The path of another computer, or none at all. Then the nearest one counts, upwards.
            while true {
                if let text = all[here + [name]] { return text }
                if here.popLast() == nil { break }
            }
            // Somewhere else, if there can't be a doubt which.
            return named[name].flatMap { $0.count == 1 ? $0.first : nil }
        }

        private static func steps(_ path: String) -> [String] { path.lowercased().split { $0 == "/" || $0 == "\\" }.map(String.init) }
    }

    /// Called for everything before anything is read.
    mutating func keep(_ name: String, _ data: Data) { parts.add(name, data, in: "") }

    /// A zip is read by names first: what else is in there is mostly text for people.
    mutating func unpack(_ file: (name: String, data: Data)) {
        let isNamed = { (name: String, ends: [String]) in ends.contains { name.lowercased().hasSuffix($0) } }
        // The usual limits are small. A profile may be larger, whatever it is called, but not without end.
        var limits = ZipReader.Limits()
        (limits.file, limits.total) = (ConfigurationReader.mostBytes, 4 * ConfigurationReader.mostBytes)
        defer { packed = Parts() }
        do {
            var zips: [String] = []
            let entries = try ZipReader.read(file.data, limits: limits) { name in
                if isNamed(name, [".zip"]) { zips.append(name) }
                return isNamed(name, [".conf", ".yaml", ".yml", ".ovpn"])
            }
            if entries.contains(where: { isNamed($0.name, [".ovpn", ".conf"]) }) {
                // Without them the others still say what they need.
                let isKey = { isNamed($0, [".crt", ".cer", ".pem", ".key", ".ca"]) }
                for isWanted in [isKey, { !isKey($0) && (!$0.contains(".") || isNamed($0, [".txt"])) }] {
                    for entry in (try? ZipReader.read(file.data, limits: limits, isWanted: isWanted)) ?? [] { packed.add(entry.name, entry.data, in: entry.folder) }
                }
            }
            for entry in entries { add(entry.name, entry.data, from: file.name, in: entry.folder) }
            // The names of others may have been changed on the way.
            var others: [ZipReader.Entry] = []
            do { others = try ZipReader.read(file.data, limits: limits) { !$0.contains(".") || isNamed($0, [".txt", ".json"]) } } catch {
                // Then nobody could look whether there is something.
                if entries.isEmpty { throw error }
            }
            for entry in others {
                guard let text = FileKind.text(of: entry.data) else { continue }
                switch FileKind.of(text) {
                case .unknown: continue
                // A text for people begins with the address of a website.
                case .links(let links) where !entries.isEmpty && Set(links.keys).isSubset(of: ["http", "https"]): continue
                default: add(entry.name, entry.data, from: file.name, in: entry.folder)
                }
            }
            for name in zips { leave(name, .notText) }
        } catch {
            let why: Import.Problem = switch error as? ZipReader.Problem {
            case .notAZip: .notAZip
            case .locked: .locked
            case .tooLarge: .tooLarge
            case .damaged, nil: .damaged
            }
            skip(file.name, why)
        }
    }

    mutating func add(_ name: String, _ data: Data, from file: String, in folder: String = "") {
        guard data.count <= ConfigurationReader.mostBytes else { return skip(name, .tooLarge) }
        guard let text = FileKind.text(of: data) else {
            return name.lowercased().hasSuffix(".zip") ? skip(name, .notAZip) : leave(name, .notText)
        }
        let kind = FileKind.of(text)
        switch kind {
        case .configuration:
            do {
                let found = try ConfigurationReader.read(text)
                kinds.insert(.configuration)
                if !found.servers.isEmpty { useful.insert(.configuration) }
                for (server, identity) in found.servers { take(server, identity, from: file) }
                asksForLoopback = asksForLoopback || found.asksForLoopback
                found.left.forEach { add($0) }
            } catch .tooLarge { skip(name, .tooLarge) } catch { leave(name, .notText) }
        case .openVPN:
            kinds.insert(.openVPN)
            do {
                let (parts, packed) = (parts, packed)
                let found = try OpenVPNReader.read(name: folder.isEmpty ? name : "\(folder)/\(name)", text: text) { packed.find($0, from: folder) ?? parts.find($0, from: "") }
                for server in found.servers { take(server, found.identity, from: file) }
                if found.left > 0 { add(Import.Left(.special, count: found.left)) }
                useful.insert(.openVPN)
            } catch { leave(name, error) }
        case .part: spare.append(name)
        case .links(let links):
            kinds.insert(.configuration)
            ConfigurationReader.left(links).forEach { add($0) }
        case .unknown where name.lowercased().hasSuffix(".zip"): skip(name, .notAZip)
        case .unknown where [".yaml", ".yml"].contains { name.lowercased().hasSuffix($0) }: leave(name, .notText)
        case .wireGuard, .unknown:
            do {
                let found = try ConfReader.read(name: folder.isEmpty ? name : "\(folder)/\(name)", data: Data(text.utf8))
                take(found.server, found.identity, from: file)
                useful.insert(.wireGuard)
            } catch { leave(name, error as? ConfReader.Problem ?? .notText) }
        }
    }

    private mutating func take(_ server: Server, _ identity: Identity, from file: String) {
        var server = server
        let place = places[identity] ?? identities.count
        // The same names come back in every file of a provider, and the newest counts. Names that
        // people made up can stand for several servers.
        if server.place != nil || server.name != nil {
            // Twice the very same one.
            guard seen.insert(Twin(id: server.id, publicKey: server.publicKey, host: server.host, port: server.port, lines: server.lines, identity: place)).inserted else { return }
            let id = server.id
            while servers[server.id] != nil {
                numbers[id, default: 1] += 1
                server.id = "\(id)-\(numbers[id] ?? 0)"
            }
        } else if var other = servers[server.id], other.name != nil {
            // `ca-mtr-wg-301 slow` came first and is another one. The number is for that.
            repeat {
                numbers[server.id, default: 1] += 1
                other.id = "\(server.id)-\(numbers[server.id] ?? 0)"
            } while servers[other.id] != nil
            servers[other.id] = other
        }
        if place == identities.count {
            identities.append(identity)
            places[identity] = place
        }
        (server.identity, server.file) = (place, file)
        servers[server.id] = server
    }

    private mutating func leave(_ name: String, _ why: ConfReader.Problem) { left.append(Import.Left(.file(why), name: name)) }

    /// A whole file that says nothing.
    private mutating func skip(_ name: String, _ why: Import.Problem) {
        problem = problem ?? why
        leave(name, .notText)
    }

    /// The same kind of thing from several files is one line.
    private mutating func add(_ more: Import.Left) {
        if let place = left.firstIndex(where: { $0.kind == more.kind && $0.kind.isCounted }) { left[place].count += more.count } else { left.append(more) }
    }

    mutating func result() throws(Import.Problem) -> Import {
        // Beside a file that needs such things they aren't worth a word.
        if !kinds.contains(.openVPN) { for name in spare { leave(name, .noKey) } }
        // Without the keys of servers that a newer file replaced.
        let all = servers.values.sorted { $0.id < $1.id }.map { ($0, $0.identity.map { identities[$0] }) }
        if var found = Import.packed(all, left: left) {
            found.kind = useful.count == 1 ? useful.first : nil
            found.asksForLoopback = asksForLoopback
            return found
        }
        if kinds == [.openVPN], left.count == 1, case .file(let why) = left[0].kind { throw .unreadable(left[0].name ?? "", why) }
        // Something was read, and what is in it is known.
        if !kinds.isEmpty { throw .nothingUsable(left) }
        if let problem { throw problem }
        if left.count > 1 { throw .nothingUsable(left) }
        if case .file(let why) = left.first?.kind { throw .unreadable(left[0].name ?? "", why) }
        throw .nothingFound
    }
}

extension Import.Left.Kind {
    /// Files are told one by one.
    fileprivate var isCounted: Bool { if case .file = self { false } else { true } }
}

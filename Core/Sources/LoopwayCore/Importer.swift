import Foundation

/// Turns a zip or single files into servers.
public struct Import: Equatable, Sendable {
    public enum Problem: Error, Equatable, Sendable {
        /// Nothing in there looked like a Mullvad file.
        case nothingFound
        case notAZip, damaged, locked, tooLarge
        /// Known, but it needs another kind of VPN than the one in here.
        case notYet(Kind)
        /// A Clash file without one server that Loopway can use.
        case nothingUsable([Left])
        case unreadable(String, ConfReader.Problem)
    }

    /// Never empty. `Server.identity` points in here.
    public var identities: [Identity]
    public var servers: [Server]
    /// What was found and couldn't be used. The user is told all of it.
    public var left: [Left]

    public init(identities: [Identity], servers: [Server], left: [Left] = []) {
        (self.identities, self.servers, self.left) = (identities, servers, left)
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
            /// Lists the file wants to load from the internet.
            case downloads
        }

        public var kind: Kind
        public var count: Int
        /// The name of the first one, if that helps.
        public var name: String?

        public init(_ kind: Kind, count: Int = 1, name: String? = nil) { (self.kind, self.count, self.name) = (kind, count, name) }
    }

    /// What a file is, read from what is in it and not from its name.
    public enum Kind: String, CaseIterable, Sendable { case wireGuard, clash, openVPN }

    public static func read(_ files: [(name: String, data: Data)]) throws(Problem) -> Import {
        var entries: [(name: String, data: Data, file: String)] = []
        for file in files {
            guard ZipReader.looksLikeZip(file.data) || file.name.lowercased().hasSuffix(".zip") else {
                entries.append((file.name, file.data, file.name))
                continue
            }
            do {
                entries += try ZipReader.read(file.data) { $0.lowercased().hasSuffix(".conf") }.map { ($0.name, $0.data, file.name) }
            } catch let problem as ZipReader.Problem {
                switch problem {
                case .notAZip: throw .notAZip
                case .damaged: throw .damaged
                case .locked: throw .locked
                case .tooLarge: throw .tooLarge
                }
            } catch { throw .damaged }
        }
        guard !entries.isEmpty else { throw .nothingFound }

        var servers: [String: Server] = [:]
        var identities: [Identity] = []
        var left: [Left] = []
        for entry in entries {
            do {
                let result = try ConfReader.read(name: entry.name, data: entry.data)
                let place = identities.firstIndex(of: result.identity) ?? identities.count
                if place == identities.count { identities.append(result.identity) }
                var server = result.server
                (server.identity, server.file) = (place, entry.file)
                servers[server.id] = server
            } catch let problem as ConfReader.Problem {
                left.append(Left(.file(problem), name: entry.name))
            } catch { throw .damaged }
        }
        guard !identities.isEmpty else {
            if case .file(let problem) = left.first?.kind { throw .unreadable(left[0].name ?? "", problem) }
            throw .nothingFound
        }
        return Import(identities: identities, servers: servers.values.sorted { $0.id < $1.id }, left: left)
    }

    /// Adds to what is there. A server that comes back replaces the old one. If it comes back with
    /// another key, the user made a new one, and what is left of the old one can't connect anymore.
    public func added(to old: Import?) -> Import {
        guard let old else { return self }
        let mine = Dictionary(servers.map { ($0.id, $0) }) { $1 }
        var renewed: Set<Int> = []
        for server in old.servers {
            guard let new = mine[server.id], identity(of: new)?.key != old.identity(of: server)?.key else { continue }
            renewed.insert(server.identity ?? 0)
        }
        let kept = old.servers.filter { mine[$0.id] == nil && !renewed.contains($0.identity ?? 0) }
        return Self.packed(kept.map { ($0, old.identity(of: $0)) } + servers.map { ($0, identity(of: $0)) }, left: left) ?? self
    }

    /// Without the servers of one file, or nothing if none is left.
    public func without(file: String?) -> Import? {
        Self.packed(servers.filter { $0.file != file }.map { ($0, identity(of: $0)) }, left: [])
    }

    /// Only the identities that are used, each once.
    private static func packed(_ all: [(Server, Identity?)], left: [Left]) -> Import? {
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
        return Import(identities: identities, servers: servers.sorted { $0.id < $1.id }, left: left)
    }
}

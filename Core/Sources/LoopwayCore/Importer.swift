import Foundation

/// Turns a zip or single files into servers.
public struct Import: Equatable, Sendable {
    public enum Problem: Error, Equatable, Sendable {
        /// Nothing in there looked like a Mullvad file.
        case nothingFound
        case notAZip, damaged, locked, tooLarge
        /// The files belong to more than one device.
        case severalKeys
        case unreadable(String, ConfReader.Problem)
    }

    public var identity: Identity
    public var servers: [Server]
    /// Files that were left out because they couldn't be read.
    public var skipped: Int

    public init(identity: Identity, servers: [Server], skipped: Int = 0) {
        self.identity = identity
        self.servers = servers
        self.skipped = skipped
    }

    public static func read(_ files: [(name: String, data: Data)]) throws(Problem) -> Import {
        var entries: [(name: String, data: Data)] = []
        for file in files {
            guard ZipReader.looksLikeZip(file.data) || file.name.lowercased().hasSuffix(".zip") else {
                entries.append(file)
                continue
            }
            do {
                entries += try ZipReader.read(file.data) { $0.lowercased().hasSuffix(".conf") }.map { ($0.name, $0.data) }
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
        var identity: Identity?
        var skipped = 0
        var first: Problem?
        for entry in entries {
            do {
                let result = try ConfReader.read(name: entry.name, data: entry.data)
                if let identity, identity.key != result.identity.key { throw Problem.severalKeys }
                identity = identity ?? result.identity
                servers[result.server.id] = result.server
            } catch let problem as ConfReader.Problem {
                skipped += 1
                first = first ?? .unreadable(entry.name, problem)
            } catch { throw .severalKeys }
        }
        guard let identity else { throw first ?? .nothingFound }
        return Import(identity: identity, servers: servers.values.sorted { $0.id < $1.id }, skipped: skipped)
    }

    /// Files for the same device add to what is there. Those of another one replace it,
    /// because its key wouldn't fit the old servers.
    public func added(to old: Import?) -> Import {
        guard let old, old.identity.key == identity.key else { return self }
        var all = Dictionary(uniqueKeysWithValues: old.servers.map { ($0.id, $0) })
        for server in servers { all[server.id] = server }
        return Import(identity: identity, servers: all.values.sorted { $0.id < $1.id }, skipped: skipped)
    }
}

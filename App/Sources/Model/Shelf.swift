import Foundation
import LoopwayCore

/// Where the app keeps things. The key is in the Keychain and nowhere else.
@MainActor
struct Shelf {
    private let defaults = UserDefaults.standard
    private let keychain = KeychainBox(name: "identity")

    private struct Saved: Codable {
        var servers: [Server]
        var facts: [String: ServerFacts]
        var factsDate: Date?
    }

    private var file: URL { URL.applicationSupportDirectory.appending(path: "servers.json") }

    func loadServers() -> (Import, [String: ServerFacts], Date?)? {
        guard FileManager.default.fileExists(atPath: file.path) else {
            // The Keychain survives when an app is deleted. A key without servers is a leftover.
            try? keychain.delete()
            return nil
        }
        // A file that can't be read right now is no reason to lose the key.
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        guard let secret = try? keychain.load() else { return nil }
        // One alone was saved before 0.3.0.
        guard let identities = (try? JSONDecoder().decode([Identity].self, from: secret)) ?? (try? JSONDecoder().decode(Identity.self, from: secret)).map({ [$0] }),
            !identities.isEmpty
        else { return nil }
        return (Import(identities: identities, servers: saved.servers), saved.facts, saved.factsDate)
    }

    func save(_ what: Import, facts: [String: ServerFacts], date: Date?) throws {
        let before: Data?
        do {
            before = try keychain.load()
            try keychain.save(JSONEncoder().encode(what.identities))
        } catch { throw Trouble.noKeychain }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(servers: what.servers, facts: facts, factsDate: date)).write(to: file, options: .atomic)
        } catch {
            // A full phone: the servers of before would point at the wrong keys.
            if let before { try? keychain.save(before) } else { try? keychain.delete() }
            throw error
        }
        var place = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
    }

    func load<Value: Decodable>(_ key: String, _ usual: Value) -> Value {
        guard let text = defaults.string(forKey: key), let value = try? JSONDecoder().decode(Value.self, from: Data(text.utf8)) else { return usual }
        return value
    }

    func save(_ value: some Encodable, _ key: String) {
        defaults.set((try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) }, forKey: key)
    }

    func deleteServers() throws {
        try keychain.delete()
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    func deleteAll() throws {
        try deleteServers()
        if let id = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: id) }
    }
}

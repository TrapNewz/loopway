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
        guard let secret = try? keychain.load(), let identity = try? JSONDecoder().decode(Identity.self, from: secret) else { return nil }
        return (Import(identity: identity, servers: saved.servers), saved.facts, saved.factsDate)
    }

    func save(_ what: Import, facts: [String: ServerFacts], date: Date?) throws {
        do { try keychain.save(JSONEncoder().encode(what.identity)) } catch { throw Trouble.noKeychain }
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(Saved(servers: what.servers, facts: facts, factsDate: date)).write(to: file, options: .atomic)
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

    func deleteAll() throws {
        try keychain.delete()
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        if let id = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: id) }
    }
}

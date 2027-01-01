import Foundation
import LoopwayCore

/// Where the app keeps things. The key is in the Keychain and nowhere else.
@MainActor
struct Shelf {
    private let defaults = UserDefaults.standard
    /// The keys are always in one of these two, and the file with the servers says in which. So both
    /// change in the same moment, when that file is replaced. If the app ends in the middle, no
    /// server gets the key of another one.
    private static let boxes = ["identity", "identity-2"].map(KeychainBox.init)

    private struct Saved: Codable {
        var servers: [Server]
        var facts: [String: ServerFacts]
        var factsDate: Date?
        /// The name of the box with the keys. Nothing means the first, as before 0.3.0.
        var box: String?
    }

    private var file: URL { URL.applicationSupportDirectory.appending(path: "servers.json") }

    func loadServers() -> (Library, [String: ServerFacts], Date?)? {
        guard FileManager.default.fileExists(atPath: file.path) else {
            // The Keychain survives when an app is deleted. A key without servers is a leftover.
            for box in Self.boxes { try? box.delete() }
            return nil
        }
        // A file that can't be read right now is no reason to lose the key.
        guard let saved, let box = Self.box(of: saved), let secret = try? box.load() else { return nil }
        // Left over if the app ended while it was saving.
        Self.keepOnly(box)
        // One alone was saved before 0.3.0.
        guard let identities = (try? JSONDecoder().decode([Identity].self, from: secret)) ?? (try? JSONDecoder().decode(Identity.self, from: secret)).map({ [$0] }),
            !identities.isEmpty
        else { return nil }
        return (Library(Import(identities: identities, servers: saved.servers)), saved.facts, saved.factsDate)
    }

    private var saved: Saved? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } }

    private static func box(of saved: Saved) -> KeychainBox? {
        guard let name = saved.box else { return boxes[0] }
        return boxes.first { $0.name == name }
    }

    private static func keepOnly(_ box: KeychainBox) { for other in boxes where other.name != box.name { try? other.delete() } }

    func save(_ library: Library, facts: [String: ServerFacts], date: Date?) throws {
        guard let what = library.all else { return }
        // The one that isn't in use. If the file can't be read right now, the empty one.
        let used = saved.flatMap(Self.box)
        let free = Self.boxes.first { used == nil ? (try? $0.load()) == nil : $0.name != used?.name }
        let box = free ?? Self.boxes[0]
        do { try box.save(JSONEncoder().encode(what.identities)) } catch { throw Trouble.noKeychain }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(servers: what.servers, facts: facts, factsDate: date, box: box.name)).write(to: file, options: .atomic)
        } catch {
            // A full phone: all stays as it was.
            try? box.delete()
            throw error
        }
        Self.keepOnly(box)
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
        for box in Self.boxes { try box.delete() }
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    func deleteAll() throws {
        try deleteServers()
        if let id = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: id) }
    }
}

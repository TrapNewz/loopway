import Foundation

/// Every file that was imported, each on its own. Two of the same provider may have the same servers
/// with another key, and only what is used together has to fit together.
public struct Library: Equatable, Sendable {
    public struct File: Equatable, Sendable, Identifiable {
        /// As the user knows it. Nothing for what was imported before 0.3.0.
        public var name: String?
        public var content: Import

        public var id: String { name.map { "file:\($0)" } ?? "" }
    }

    /// The newest last.
    public private(set) var files: [File] = []

    public init() {}

    /// From what was saved.
    public init(_ all: Import) {
        var order: [String?] = []
        for server in all.servers where !order.contains(server.file) { order.append(server.file) }
        let groups = Dictionary(grouping: all.servers, by: \.file)
        files = order.compactMap { name in
            Import.packed((groups[name] ?? []).map { ($0, all.identity(of: $0)) }, left: []).map { File(name: name, content: $0) }
        }
    }

    /// All in one, for saving. The same ID can be in there several times, once for each file.
    public var all: Import? {
        Import.packed(files.flatMap { file in file.content.servers.map { ($0, file.content.identity(of: $0)) } }, left: [], isSorted: false)
    }

    public var isEmpty: Bool { files.isEmpty }
    public var names: [String?] { files.map(\.name) }

    public subscript(name: String?) -> Import? { files.first { $0.name == name }?.content }

    /// What some of them have together. If two have the same server, the newer file counts.
    public func content(of names: some Collection<String?>) -> Import? {
        files.filter { names.contains($0.name) }.reduce(nil) { $1.content.added(to: $0) }
    }

    /// Adds what was imported and says under which names it is here now. The same file once more takes
    /// the place of the old one. One that only has the same name gets a number.
    @discardableResult public mutating func add(_ new: Import) -> [String?] {
        let known = files.flatMap(\.content.identities)
        return Library(new.withLogins(of: known)).files.map { file in
            let file = file
            // `servers (1).zip` is what a browser calls a second download of the same.
            if let old = files.first(where: { $0.content.has(file.content) }) {
                // Another file may have brought the login meanwhile.
                replace(old.name, with: file.content.named(old.name).added(to: old.content))
                return old.name
            }
            if let old = files.first(where: { $0.name == file.name }), file.content.isLater(than: old.content) {
                replace(old.name, with: file.content.added(to: old.content))
                return old.name
            }
            let name = free(file.name)
            files.append(File(name: name, content: file.content.named(name)))
            return name
        }
    }

    public mutating func remove(_ name: String?) { files.removeAll { $0.name == name } }

    /// What was typed for one file counts for all that share its secret.
    public func with(_ login: OpenVPN.Login, forFile name: String?) -> Library {
        guard let keys = self[name]?.keys(ofFile: name) else { return self }
        var new = self
        for place in files.indices { new.files[place].content = files[place].content.with(login, for: keys) }
        return new
    }

    private mutating func replace(_ name: String?, with content: Import) {
        guard let place = files.firstIndex(where: { $0.name == name }) else { return }
        files[place].content = content.named(name)
    }

    /// `home.conf`, and for another one `home 2.conf`.
    private func free(_ name: String?) -> String? {
        guard names.contains(name) else { return name }
        let text = (name ?? "") as NSString
        let end = text.pathExtension.isEmpty ? "" : ".\(text.pathExtension)"
        return (2...).lazy.map { "\(text.deletingPathExtension) \($0)\(end)" }.first { !names.contains($0) }
    }
}

extension Import {
    fileprivate func named(_ name: String?) -> Import {
        var new = self
        for place in servers.indices { new.servers[place].file = name }
        return new
    }

    /// Whether all of the other one is in here already.
    fileprivate func has(_ other: Import) -> Bool {
        let mine = Set(servers.map(whole))
        return other.servers.allSatisfy { mine.contains(other.whole($0)) }
    }

    /// Whether this can be a newer version of a file with the same name: the same key, or the same servers.
    fileprivate func isLater(than old: Import) -> Bool {
        if !Set(identities.map(\.key)).isDisjoint(with: old.identities.map(\.key)) { return true }
        return !Set(servers.map(\.machine)).isDisjoint(with: old.servers.map(\.machine))
    }
}

extension Server {
    fileprivate var machine: [String] { [publicKey, host] }
}

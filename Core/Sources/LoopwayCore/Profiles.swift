import Foundation

/// A few files and how they are used. What was chosen while it was in use is kept in it.
public struct Profile: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    /// Nothing as long as the user gave it none. Then it is called like its files.
    public var name: String?
    /// The names of files in the library.
    public var files: [String?]
    public var mode: Mode
    public var dns: DNSChoice
    public var choice: Choice

    public init(id: String = UUID().uuidString, name: String? = nil, files: [String?] = [], mode: Mode = .vpnAndLoopback, dns: DNSChoice = DNSChoice(), choice: Choice = .smart) {
        (self.id, self.name, self.files, self.mode, self.dns, self.choice) = (id, name, files, mode, dns, choice)
    }

    /// Nobody put anything into it yet, and it waits for a file.
    public var isWaiting: Bool { files.isEmpty && mode.hasVPN }

    fileprivate func isFor(_ names: [String?]) -> Bool { mode.hasVPN && Set(files) == Set(names) }
}

/// All of them. There always is one, and one is in use.
public struct Profiles: Hashable, Codable, Sendable {
    public private(set) var all: [Profile]
    public private(set) var active: String

    public init(_ first: Profile = Profile()) { (all, active) = ([first], first.id) }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let all = try box.decode([Profile].self, forKey: .all)
        guard let first = all.first else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "none")) }
        let active = try box.decode(String.self, forKey: .active)
        (self.all, self.active) = (all, all.contains { $0.id == active } ? active : first.id)
    }

    /// For who had none before 0.5.0: what is there goes on as it was. Each file was imported on its
    /// own, so each can also be used alone, if that isn't a hundred.
    public init(files: [String?], mode: Mode, dns: DNSChoice, choice: Choice) {
        self.init(Profile(files: files, mode: mode, dns: dns, choice: choice))
        guard (2...5).contains(files.count) else { return }
        all += files.map { Profile(files: [$0], mode: Mode(.vpn, hasLoopback: mode.hasLoopback), dns: dns) }
    }

    public var current: Profile {
        get { all.first { $0.id == active } ?? all[0] }
        set { if let place = all.firstIndex(where: { $0.id == active }) { all[place] = newValue } }
    }

    public subscript(id: String) -> Profile? { all.first { $0.id == id } }

    public mutating func use(_ id: String) { if self[id] != nil { active = id } }

    /// Changes one, or adds it.
    public mutating func put(_ new: Profile) { if let place = all.firstIndex(where: { $0.id == new.id }) { all[place] = new } else { all.append(new) } }

    /// The last one stays.
    public mutating func remove(_ id: String) {
        guard all.count > 1, let place = all.firstIndex(where: { $0.id == id }) else { return }
        all.remove(at: place)
        if active == id { active = all[min(place, all.count - 1)].id }
    }

    /// The one that has just these files. If there is none it is made, with the DNS and the loopback that are
    /// in use now: who set them up once doesn't want to do it again for every file.
    public mutating func profile(for files: [String?], hasLoopback: Bool? = nil) -> Profile {
        if current.isFor(files) { return current }
        if let known = all.first(where: { $0.isFor(files) }) { return known }
        // The first one still waits if another was made before there was a file.
        if let place = all.firstIndex(where: \.isWaiting) {
            all[place].files = files
            if let hasLoopback { all[place].mode = Mode(.vpn, hasLoopback: hasLoopback) }
            return all[place]
        }
        let new = Profile(files: files, mode: Mode(.vpn, hasLoopback: hasLoopback ?? current.mode.hasLoopback), dns: current.dns)
        all.append(new)
        return new
    }

    /// Files that were imported. Nothing if they are in use now, or else the profile that has them.
    public mutating func took(_ files: [String?], hasLoopback: Bool) -> Profile? {
        if current.mode.hasVPN, Set(files).isSubset(of: current.files) { return nil }
        if current.isWaiting {
            current.files = files
            return nil
        }
        return profile(for: files, hasLoopback: hasLoopback ? true : nil)
    }

    /// After files were removed. A profile for a VPN goes with its last file. If that was the one in use,
    /// another with servers takes its place. Without one it goes on with the files nobody has, and only
    /// without any it stays and waits.
    public mutating func keepOnly(_ files: [String?]) {
        let lost = { (profile: Profile) in !profile.files.isEmpty && profile.mode.hasVPN && !profile.files.contains(where: files.contains) }
        if lost(current), let next = all.first(where: { $0.mode.hasVPN && $0.files.contains(where: files.contains) }) { active = next.id }
        all = all.filter { $0.id == active || !lost($0) }.map { profile in
            var profile = profile
            profile.files = profile.files.filter(files.contains)
            return profile
        }
        if current.isWaiting { current.files = files }
    }
}

extension Payload {
    /// The cities where a server is the same as before. Numbers of the others say nothing about the new ones.
    public func sameCities(as old: Payload) -> Set<String> {
        let before = Set(old.servers.map { [$0.city, $0.host] })
        return Set(servers.filter { before.contains([$0.city, $0.host]) }.map(\.city))
    }
}

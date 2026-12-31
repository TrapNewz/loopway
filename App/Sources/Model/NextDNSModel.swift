import Foundation
import LoopwayCore
import SwiftUI

/// The user's own NextDNS account: the key, its profiles, and the numbers of one of them.
@MainActor @Observable
final class NextDNSModel {
    /// True once a key was accepted and saved.
    private(set) var hasKey = false
    private(set) var profiles: [NextDNS.Profile] = []
    /// The ID of the chosen one.
    private(set) var profile: String?
    private(set) var range = NextDNS.Range.day
    /// The numbers of `range`. The old ones stay while new ones are loaded.
    private(set) var dashboard: NextDNS.Dashboard?
    private(set) var loadedAt: Date?
    /// While a typed key is tried.
    private(set) var isConnecting = false
    private(set) var isLoading = false
    private(set) var problem: NextDNS.Problem?
    private(set) var usage = NextDNS.Usage.unknown

    /// The profile this iPhone's lookups are sent to, or nothing if they don't go to NextDNS.
    @ObservationIgnored var used: @MainActor () -> String? = { nil }

    /// For the live log. Never with anything of the account in it.
    @ObservationIgnored var note: @MainActor (String) -> Void = { _ in }

    /// What the chosen profile recorded.
    @ObservationIgnored let log = NextDNSLogModel()

    /// Only here and in the app's Keychain. The VPN part never gets it.
    @ObservationIgnored private var key: NextDNS.Key?
    @ObservationIgnored private let box = KeychainBox(name: "nextdns")
    @ObservationIgnored private let shelf = Shelf()

    // These count up, so that an old answer never overwrites a newer one.
    @ObservationIgnored private var keys = 0
    @ObservationIgnored private var loads = 0
    @ObservationIgnored private var checks = 0
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// When the connection or its DNS changed.
    @ObservationIgnored private var changed: ContinuousClock.Instant?

    init() {
        profile = shelf.load("nextdns.profile", String?.none)
        range = shelf.load("nextdns.range", .day)
        log.key = { [weak self] in self?.key }
        #if !targetEnvironment(simulator)
            guard shelf.load("nextdns", false) else {
                // The Keychain survives when an app is deleted. This would be a leftover. But iOS can
                // start the app before the iPhone was unlocked for the first time, and then the
                // settings can't be read either. So only what can be read is one.
                if (try? box.load()) != nil { try? box.delete() }
                return
            }
            key = (try? box.load()).flatMap { NextDNS.Key(String(decoding: $0, as: UTF8.self)) }
            hasKey = key != nil
        #endif
    }

    // MARK: The account

    /// Tries a key, and keeps it only if NextDNS accepts it. Answers whether it did.
    @discardableResult func connect(key pasted: String) async -> Bool {
        guard !isConnecting else { return false }
        (isConnecting, problem) = (true, nil)
        defer { isConnecting = false }
        guard let new = NextDNS.Key(pasted) else {
            problem = .wrongKey
            return false
        }
        keys += 1
        let mine = keys
        let result = await Self.findProfiles(new)
        // Forgotten meanwhile, or the screen was left.
        guard keys == mine, !Task.isCancelled else { return false }
        switch result {
        case .failure(let why):
            problem = why
            return false
        case .success(let found):
            #if !targetEnvironment(simulator)
                do { try box.save(Data(new.text.utf8)) } catch {
                    problem = .other("Keychain")
                    return false
                }
                shelf.save(true, "nextdns")
            #endif
            stopLoading()
            key = new
            let ids = found.map(\.id)
            // Typed with a capital letter it is still the same one.
            let wanted = [profile, used()].compactMap { $0?.lowercased() }
            let picked = wanted.compactMap { one in ids.first { $0.lowercased() == one } }.first ?? ids.first
            withAnimation(Motion.spatial) { (hasKey, profiles, dashboard, loadedAt) = (true, found, nil, nil) }
            keep(picked)
            return true
        }
    }

    /// Deletes the key and everything that was loaded.
    func forget() throws {
        #if !targetEnvironment(simulator)
            try box.delete()
        #endif
        shelf.save(false, "nextdns")
        keys += 1
        key = nil
        stopLoading()
        log.clear()
        connectionChanged()
        withAnimation(Motion.spatial) { (hasKey, profiles, dashboard, loadedAt, problem) = (false, [], nil, nil, nil) }
        keep(nil)
    }

    func choose(profile new: String) {
        guard new != profile, NextDNS.Resolver(profile: new) != nil else { return }
        stopLoading()
        log.clear()
        keep(new)
        // Numbers of another profile would be wrong here, also for a moment.
        withAnimation(Motion.spatial) { (dashboard, loadedAt, problem) = (nil, nil, nil) }
        // What was found out is about the old one.
        checks += 1
        usage = .unknown
        Task { await load() }
    }

    private func keep(_ new: String?) {
        profile = new
        shelf.save(new, "nextdns.profile")
    }

    // MARK: The numbers

    func show(_ new: NextDNS.Range) async {
        guard new != range else { return }
        withAnimation(Motion.spatial) { range = new }
        shelf.save(new, "nextdns.range")
        await load()
    }

    /// For screens that appear, and for an app that was away. What was on its way then was cut
    /// off, and "can't be reached" would say something about the iPhone's sleep.
    func refresh() async {
        let age = loadedAt.map { Date.now.timeIntervalSince($0) } ?? .infinity
        if isLoading || problem != nil || age > 60 { await load() }
    }

    /// Loads the numbers again.
    func load() async {
        guard let key else { return }
        stopLoading()
        let mine = loads
        isLoading = true
        // Not in the task of the screen: that one ends with every change of the screen.
        let work = Task { await fetch(key, mine) }
        loading = work
        await work.value
    }

    private func stopLoading() {
        loading?.cancel()
        loading = nil
        loads += 1
        isLoading = false
    }

    private func fetch(_ key: NextDNS.Key, _ mine: Int) async {
        // Every time: they are made, named and deleted on the website.
        async let list = Self.findProfiles(key)
        if profile == nil {
            let result = await list
            guard loads == mine else { return }
            // The numbers work without the names, but not without a profile.
            guard case .success(let found) = result else {
                if case .failure(let why) = result { finish(dashboard, why) }
                return
            }
            profiles = found
            keep(found.first?.id)
        }
        guard let resolver = profile.flatMap(NextDNS.Resolver.init) else { return finish(nil, .noProfile) }
        let range = range
        #if targetEnvironment(simulator)
            try? await Task.sleep(for: .seconds(0.4))
            guard loads == mine else { return }
            finish(NextDNSDemo.dashboard(range), nil, isNew: true)
        #else
            let (zone, language) = (TimeZone.current.identifier, Words.isFrench ? "fr" : "en")
            let questions = Dictionary(
                uniqueKeysWithValues: NextDNS.Part.allCases.map { ($0, $0.url(resolver, range, zone: zone, language: language)) })
            let answers = await NextDNSClient.ask(questions, key: key)
            // Another range, profile or key was chosen while this was on its way.
            guard loads == mine else { return }
            let (new, isNew, why) = NextDNS.Dashboard.made(from: answers, range: range, old: dashboard)
            finish(new, why, isNew: isNew)
        #endif
        // The numbers don't wait for it.
        guard case .success(let found) = await list, loads == mine, found != profiles else { return }
        withAnimation(Motion.spatial) { profiles = found }
    }

    private func finish(_ new: NextDNS.Dashboard?, _ why: NextDNS.Problem?, isNew: Bool = false) {
        withAnimation(Motion.spatial) {
            (dashboard, problem, isLoading) = (new, why, false)
            if isNew { loadedAt = .now } else if new == nil { loadedAt = nil }
        }
    }

    private static func findProfiles(_ key: NextDNS.Key) async -> Result<[NextDNS.Profile], NextDNS.Problem> {
        #if targetEnvironment(simulator)
            try? await Task.sleep(for: .seconds(0.4))
            return .success(NextDNSDemo.profiles)
        #else
            return await NextDNSClient.ask(NextDNS.profilesURL, key: key).flatMap { answer in
                Result { () throws(NextDNS.Problem) in try NextDNS.profiles(answer) }
            }
        #endif
    }

    // MARK: Whether it is in use

    /// Asks NextDNS whether this iPhone's lookups arrive there.
    func checkUsage() async {
        checks += 1
        let mine = checks
        usage = .checking
        #if targetEnvironment(simulator)
            let found = isPosedUnclear ? NextDNS.Usage.unclear : used() == nil ? .inactive : .active(way: "DOH")
        #else
            // After a change iOS keeps asking the old server for a moment. Its answer would be a
            // wrong no.
            if let changed {
                try? await Task.sleep(until: changed + .seconds(2), clock: .continuous)
                guard checks == mine else { return }
            }
            // The answer names the profile in a way that only the list explains.
            if let key, profiles.isEmpty, case .success(let list) = await Self.findProfiles(key), self.key == key, profiles.isEmpty { profiles = list }
            var found = await askUsage()
            // One lost answer right after connecting is nothing to worry anyone with.
            if found == .offline || found == .unclear, checks == mine, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if checks == mine, !Task.isCancelled { found = await askUsage() }
            }
        #endif
        guard checks == mine else { return }
        usage = Task.isCancelled ? .unknown : found
    }

    #if !targetEnvironment(simulator)
        private func askUsage() async -> NextDNS.Usage {
            switch await NextDNSClient.ask(NextDNS.testURL, key: nil) {
            case .success(let answer):
                // The profile whose numbers are on the screen. A typed one may be of somebody else.
                var found = answer.status == 200 ? NextDNS.usage(answer.data, profile: profile ?? used(), known: profiles) : .unclear
                if case .active = found, let used = used(), let profile, used.lowercased() != profile.lowercased(),
                    profiles.first(where: { $0.id == profile })?.fingerprint == nil
                { found = .otherProfile }
                // Another app sends them there, and without the list nobody can tell to which one.
                if case .active = found, used() == nil, profiles.first(where: { $0.id == profile })?.fingerprint == nil { return .unclear }
                if found == .unclear {
                    let kind = answer.data.first == UInt8(ascii: "<") ? "a web page" : "\(answer.data.count) bytes"
                    note("NextDNS doesn't say if this iPhone uses it: HTTP \(answer.status), \(kind)")
                }
                return found
            case .failure(let why):
                note("Couldn't ask NextDNS if this iPhone uses it: \(why)")
                return .offline
            }
        }
    #endif

    /// The usage is only true for the connection it was asked in.
    func connectionChanged() {
        checks += 1
        changed = .now
        usage = .unknown
    }

    #if targetEnvironment(simulator)
        @ObservationIgnored private var isPosedUnclear = false

        /// For pictures: an account with numbers, without waiting.
        func pose(isUnclear: Bool = false) {
            isPosedUnclear = isUnclear
            (key, hasKey, profiles) = (NextDNS.Key("made-up-for-pictures"), true, NextDNSDemo.profiles)
            (profile, range, usage) = (NextDNSDemo.profiles[0].id, .day, isUnclear ? .unclear : .active(way: "DOH"))
            (dashboard, loadedAt) = (NextDNSDemo.dashboard(.day), .now)
        }
    #endif
}

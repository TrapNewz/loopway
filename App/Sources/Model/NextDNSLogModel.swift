import Foundation
import LoopwayCore
import SwiftUI

/// The log of the chosen NextDNS profile, and new lookups as they come.
///
/// It says which sites someone visits. So it is only kept here while the log is on the screen, and
/// never written down: not to a file, and not into Loopway's own log either.
@MainActor @Observable
final class NextDNSLogModel {
    enum State: Equatable {
        case loading
        case live
        /// The user stopped it.
        case paused
        /// The line broke, and is tried again.
        case waiting
        /// The profile records nothing, so there is nothing to wait for.
        case notRecording
        case failed(NextDNS.Problem)
    }

    private(set) var state = State.loading
    /// Newest first.
    var lookups: [NextDNS.Lookup] { list.all }
    /// New ones that wait, because someone reads further down. The rows would move under their eyes.
    private(set) var held = 0
    /// Names are left out by a setting of the profile.
    private(set) var hidesDomains = false
    private(set) var isLoadingOlder = false
    private(set) var hasOlderFailed = false
    var hasOlder: Bool { list.hasOlder }

    var filter = NextDNS.LogFilter()
    var isLive = true
    /// Whether the newest row can be seen.
    @ObservationIgnored var isAtTop = true { didSet { if isAtTop, !oldValue { flush() } } }

    @ObservationIgnored var key: @MainActor () -> NextDNS.Key? = { nil }

    private var list = LookupList()
    /// What `list` was loaded for, and when it was right the last time.
    @ObservationIgnored private var loaded: Wanted?
    @ObservationIgnored private var seen = ContinuousClock.now
    /// Where the line goes on after a break. Not in `list`, or every lookup would draw all rows.
    @ObservationIgnored private var last: String?
    @ObservationIgnored private var fresh: [NextDNS.Lookup] = []
    @ObservationIgnored private var flushing: Task<Void, Never>?
    /// Counts up when everything is thrown away, so that a late answer doesn't bring it back.
    @ObservationIgnored private var wave = 0

    private struct Wanted: Equatable {
        var profile: String
        var filter: NextDNS.LogFilter
    }

    /// After this long the lookups in between may be more than anyone wants to catch up with.
    private static let longestGap = Duration.seconds(600)

    /// Runs as long as the log is on the screen. The screen starts it again when the profile, the
    /// filter or the pause changes.
    func run(_ resolver: NextDNS.Resolver) async {
        guard let key = key() else { return }
        let wanted = Wanted(profile: resolver.profile, filter: filter)
        let isGone = seen.duration(to: .now) > Self.longestGap
        if loaded != wanted || isGone || state != .live && state != .paused && state != .waiting {
            guard await load(resolver, wanted, key) else { return }
        }
        guard isLive else {
            withAnimation(Motion.color) { state = .paused }
            return
        }
        await follow(resolver, key)
    }

    /// Nothing stays when the screen is left.
    func clear() {
        wave += 1
        flushing?.cancel()
        (flushing, fresh, loaded, last) = (nil, [], nil, nil)
        (list, held, state, hidesDomains, isLoadingOlder, hasOlderFailed) = (LookupList(), 0, .loading, false, false, false)
        (filter, isLive, isAtTop) = (NextDNS.LogFilter(), true, true)
    }

    // MARK: Loading

    /// The newest page. Answers whether there is something to follow.
    private func load(_ resolver: NextDNS.Resolver, _ wanted: Wanted, _ key: NextDNS.Key) async -> Bool {
        let mine = wave
        flushing?.cancel()
        (flushing, fresh, held, loaded) = (nil, [], 0, nil)
        withAnimation(Motion.color) { state = .loading }
        let (page, settings) = await Self.ask(resolver, wanted.filter, key)
        guard mine == wave, !Task.isCancelled else { return false }
        switch page {
        case .failure(let why):
            withAnimation(Motion.color) {
                list = LookupList()
                state = .failed(why)
            }
            return false
        case .success(let page):
            (loaded, seen, hasOlderFailed) = (wanted, .now, false)
            withAnimation(Motion.color) {
                list.start(page)
                last = page.stream
                hidesDomains = settings?.hidesDomains ?? false
                // What was recorded before it was turned off can still be read.
                if settings?.isOn == false { state = .notRecording }
            }
            return settings?.isOn != false
        }
    }

    func loadOlder() async {
        guard let wanted = loaded, let cursor = list.cursor, hasOlder, !isLoadingOlder, let key = key(), let resolver = NextDNS.Resolver(profile: wanted.profile)
        else { return }
        let mine = wave
        (isLoadingOlder, hasOlderFailed) = (true, false)
        let page = await Self.askOlder(resolver, wanted.filter, key, cursor)
        guard mine == wave else { return }
        isLoadingOlder = false
        // Another filter was chosen meanwhile.
        guard loaded == wanted, list.cursor == cursor else { return }
        switch page {
        case .success(let page): list.addOlder(page)
        case .failure: hasOlderFailed = true
        }
    }

    // MARK: Live

    private func follow(_ resolver: NextDNS.Resolver, _ key: NextDNS.Key) async {
        var pause = 1.0
        while !Task.isCancelled {
            let (mine, began) = (wave, ContinuousClock.now)
            let why = await Self.follow(
                resolver, filter, key, after: last,
                opened: { if mine == self.wave { withAnimation(Motion.color) { self.state = .live } } },
                take: { if mine == self.wave { self.take($0) } })
            guard mine == wave else { return }
            flush()
            if state == .live { seen = .now }
            guard !Task.isCancelled else { return }
            switch why {
            // Asking again won't change these.
            case .wrongKey, .noProfile:
                withAnimation(Motion.color) { state = .failed(why!) }
                return
            case .tooMany: pause = max(pause, 30)
            case .offline, .other, nil: break
            }
            // It worked for a while, so this is the first time again.
            if state == .live, began.duration(to: .now) > .seconds(20), why != .tooMany { pause = 1 }
            withAnimation(Motion.color) { state = .waiting }
            try? await Task.sleep(for: .seconds(pause))
            pause = min(60, pause * 2)
        }
    }

    /// A page of a website asks for dozens of names at once. They come onto the screen together.
    private func take(_ event: NextDNS.Event) {
        last = event.id ?? last
        guard let lookup = NextDNS.lookup(event) else { return }
        fresh.append(lookup)
        if fresh.count > LookupList.most { fresh.removeFirst(fresh.count - LookupList.most) }
        guard flushing == nil else { return }
        flushing = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            flush()
        }
    }

    private func flush() {
        flushing?.cancel()
        flushing = nil
        guard isAtTop else { return withAnimation(Motion.color) { held = fresh.count } }
        guard !fresh.isEmpty || held > 0 else { return }
        let new = fresh
        fresh = []
        withAnimation(Motion.spatial) {
            list.add(new)
            held = 0
        }
    }

    // MARK: Asking

    #if targetEnvironment(simulator)
        private static func ask(
            _ resolver: NextDNS.Resolver, _ filter: NextDNS.LogFilter, _ key: NextDNS.Key
        ) async -> (Result<NextDNS.LogPage, NextDNS.Problem>, NextDNS.LogSettings?) {
            try? await Task.sleep(for: .seconds(0.3))
            let isOn = UserDefaults.standard.string(forKey: "logging") != "off"
            return (.success(NextDNS.LogPage(lookups: isOn ? NextDNSDemo.lookups(filter) : [], cursor: isOn ? "older" : nil, stream: "0")), NextDNS.LogSettings(isOn: isOn, hidesDomains: false))
        }

        private static func askOlder(
            _ resolver: NextDNS.Resolver, _ filter: NextDNS.LogFilter, _ key: NextDNS.Key, _ cursor: String
        ) async -> Result<NextDNS.LogPage, NextDNS.Problem> {
            try? await Task.sleep(for: .seconds(0.3))
            return .success(NextDNS.LogPage(lookups: NextDNSDemo.lookups(filter, until: .now.addingTimeInterval(-600))))
        }

        private static func follow(
            _ resolver: NextDNS.Resolver, _ filter: NextDNS.LogFilter, _ key: NextDNS.Key, after id: String?,
            opened: @MainActor () -> Void, take: @MainActor (NextDNS.Event) -> Void
        ) async -> NextDNS.Problem? {
            opened()
            var number = Int(id ?? "") ?? 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                number += 1
                let one = NextDNSDemo.lookup(number, at: .now)
                guard !Task.isCancelled, NextDNSDemo.fits(one, filter), let data = NextDNSDemo.event(one) else { continue }
                take(NextDNS.Event(id: "\(number)", data: data))
            }
            return nil
        }
    #else
        private static var language: String { Words.isFrench ? "fr" : "en" }

        private static func ask(
            _ resolver: NextDNS.Resolver, _ filter: NextDNS.LogFilter, _ key: NextDNS.Key
        ) async -> (Result<NextDNS.LogPage, NextDNS.Problem>, NextDNS.LogSettings?) {
            let answers = await NextDNSClient.ask(
                ["page": NextDNS.logURL(resolver, filter, language: language), "settings": NextDNS.logSettingsURL(resolver)], key: key)
            // Without the settings the log still works.
            let settings = answers["settings"].flatMap { try? $0.get() }.flatMap { try? NextDNS.logSettings($0) }
            return (read(answers["page"] ?? .failure(.offline)), settings)
        }

        private static func askOlder(
            _ resolver: NextDNS.Resolver, _ filter: NextDNS.LogFilter, _ key: NextDNS.Key, _ cursor: String
        ) async -> Result<NextDNS.LogPage, NextDNS.Problem> {
            read(await NextDNSClient.ask(NextDNS.logURL(resolver, filter, language: language, after: cursor), key: key))
        }

        private static func read(_ answer: Result<NextDNS.Answer, NextDNS.Problem>) -> Result<NextDNS.LogPage, NextDNS.Problem> {
            answer.flatMap { answer in Result { () throws(NextDNS.Problem) in try NextDNS.logPage(answer) } }
        }

        private static func follow(
            _ resolver: NextDNS.Resolver, _ filter: NextDNS.LogFilter, _ key: NextDNS.Key, after id: String?,
            opened: @MainActor () -> Void, take: @MainActor (NextDNS.Event) -> Void
        ) async -> NextDNS.Problem? {
            await NextDNSClient.follow(NextDNS.streamURL(resolver, filter, language: language, after: id), key: key, opened: opened, take: take)
        }
    #endif
}

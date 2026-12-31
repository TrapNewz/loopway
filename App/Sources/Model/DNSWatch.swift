import Foundation
import LoopwayCore
import Network
import SwiftUI

/// Whether names are found through the DNS that is set right now.
@MainActor @Observable
final class DNSWatch {
    enum State: Equatable {
        case unknown, checking
        case works(milliseconds: Int)
        /// Connected, but no name is found. The user has to hear that, and gets a way back.
        case fails
        /// No name was found, but it isn't known whose fault that is.
        case unclear
    }

    private(set) var state = State.unknown

    /// Whether the VPN itself has a connection. Asked before the DNS gets the blame.
    @ObservationIgnored var tunnelWorks: @MainActor () async -> Bool = { true }
    /// Counts up, so that an old answer never overwrites a newer one.
    @ObservationIgnored private var asked = 0

    @ObservationIgnored private var again: Task<Void, Never>?

    /// Looks up a name nobody can have remembered. Only useful while connected.
    func check() async {
        asked += 1
        let mine = asked
        again?.cancel()
        state = .checking
        #if targetEnvironment(simulator)
            let found = State.works(milliseconds: 18)
        #else
            let found = await look()
        #endif
        guard asked == mine else { return }
        state = Task.isCancelled ? .unknown : found
        #if !targetEnvironment(simulator)
            if state != .unknown { again = Task { await keepLooking(mine) } }
        #endif
    }

    /// What was found is only true for the connection and the DNS it was found with.
    func reset() {
        asked += 1
        again?.cancel()
        state = .unknown
    }

    /// A check comes in a moment. Until then nobody else has to begin one.
    func expect() { state = .checking }

    #if targetEnvironment(simulator)
        /// For pictures.
        func pose(_ new: State) { state = new }
    #endif

    /// Below these two every name has an address, whether somebody uses it or not, so a random one
    /// is found but in no memory on the way. It has to be a name that is found: iOS says "no such
    /// name" also when no server answered. Two operators, in case a filter blocks one of them.
    /// Only the name is looked up, nothing is sent there, and nothing in it says who asks or why.
    private static let everyone = ["github.io", "wordpress.com"]

    private func look() async -> State {
        for place in Self.everyone {
            if let time = await Self.find(place) { return .works(milliseconds: time) }
            if Task.isCancelled { return .unknown }
        }
        // Without internet or a VPN connection it isn't the DNS that fails.
        guard await Self.isOnline(), await tunnelWorks() else { return .unclear }
        // The connection may have come back only now. Then the names were lost with it.
        if let time = await Self.find(Self.everyone[0]) { return .works(milliseconds: time) }
        return .fails
    }

    /// A warning must not outlive its reason, and neither may "works": a server at home is gone
    /// after the front door, and the VPN stays connected. Nothing else would look again before the
    /// connection or the DNS changes. While the app is away this rests, and goes on at once when it
    /// is back.
    private func keepLooking(_ mine: Int) async {
        while true {
            let worked = if case .works = state { true } else { false }
            try? await Task.sleep(for: .seconds(worked ? 60 : 10))
            guard asked == mine, !Task.isCancelled else { return }
            let time = await Self.find(Self.everyone[0])
            guard asked == mine, !Task.isCancelled else { return }
            if let time {
                if !worked { state = .works(milliseconds: time) }
            } else if worked || state == .unclear {
                // One lookup can get lost. This asks more than once before it says so. And whose
                // fault it is may be known now.
                let found = await look()
                guard asked == mine, !Task.isCancelled else { return }
                if case .works = found, worked {} else if found != state { state = found }
            }
        }
    }

    /// How many milliseconds it took to find a name there, or nothing.
    private static func find(_ place: String) async -> Int? {
        let name = "hello-\(Int.random(in: 100_000...999_999)).\(place)"
        let start = ContinuousClock.now
        guard await DNSLookup.addresses(of: name, within: 5) != nil else { return nil }
        return max(1, Int((ContinuousClock.now - start) / .milliseconds(1)))
    }

    private static func isOnline() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied }
        return false
    }
}

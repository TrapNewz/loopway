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
    }

    private(set) var state = State.unknown

    /// Whether the VPN itself has a connection. Asked before the DNS gets the blame.
    @ObservationIgnored var tunnelWorks: @MainActor () async -> Bool = { true }
    /// Counts up, so that an old answer never overwrites a newer one.
    @ObservationIgnored private var asked = 0

    /// Looks up a name nobody can have remembered. Only useful while connected.
    func check() async {
        asked += 1
        let mine = asked
        state = .checking
        #if targetEnvironment(simulator)
            let found = State.works(milliseconds: 18)
        #else
            let found = await look()
        #endif
        guard asked == mine else { return }
        state = Task.isCancelled ? .unknown : found
    }

    /// What was found is only true for the connection and the DNS it was found with.
    func reset() {
        asked += 1
        state = .unknown
    }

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
            let name = "hello-\(Int.random(in: 100_000...999_999)).\(place)"
            let start = ContinuousClock.now
            if await DNSLookup.addresses(of: name, within: 5) != nil {
                return .works(milliseconds: max(1, Int((ContinuousClock.now - start) / .milliseconds(1))))
            }
            if Task.isCancelled { return .unknown }
        }
        // Without internet or a VPN connection it isn't the DNS that fails.
        guard await Self.isOnline(), await tunnelWorks() else { return .unknown }
        return .fails
    }

    private static func isOnline() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied }
        return false
    }
}

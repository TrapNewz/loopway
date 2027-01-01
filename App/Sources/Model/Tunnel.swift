import Foundation
import LoopwayCore

/// What went wrong, in a way that can be explained.
enum Trouble: Error, Equatable {
    /// The signature doesn't allow a VPN.
    case noEntitlement
    /// The signing tool left the extension out.
    case noExtension
    /// "Don't Allow" was tapped.
    case notAllowed
    case noKeychain
    /// iOS didn't start the VPN part, or it ended at once.
    case notStarted(String)
    /// The VPN part runs but doesn't answer.
    case silent
    /// The VPN part works, but server after server gives no answer.
    case nobody
    /// The server lets nobody in with this file, and the file wants nothing that could be typed.
    case turnedAway
    case other(String)
}

enum TunnelState { case off, starting, on, stopping }

/// The VPN as the app sees it: the real one, or one that only pretends.
@MainActor
protocol Tunnel: AnyObject {
    var state: TunnelState { get }
    /// True once iOS has asked and the answer was yes.
    var isInstalled: Bool { get }
    /// What happened on the app's side, for the live log.
    var log: LogBook { get }
    func note(_ text: String, isError: Bool)
    /// Called after every change of the state.
    var changed: () -> Void { get set }

    func load() async
    /// Asks for permission the first time.
    func install(_ settings: TunnelSettings, _ auto: AutoConnect) async throws
    func start(_ payload: Payload, _ auto: AutoConnect) async throws
    func stop() async
    func send(_ request: Request) async -> Answer?
    /// Why it stopped by itself, if it did.
    func lastProblem() async -> String?
    /// Deletes the VPN and what the extension keeps.
    func remove() async throws
}

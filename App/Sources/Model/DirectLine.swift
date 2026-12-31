import CryptoKit
import Foundation
import LoopwayCore
import Network
import Synchronization

/// Asks the extension on its port of 127.0.0.1. See `Desk` for why.
enum DirectLine {
    enum Reply: Sendable {
        case answered(Data)
        /// Nobody listens there who knows the secret.
        case nobody(String)
        /// Someone took the question, and said nothing.
        case silent
    }

    private static let box = KeychainBox(name: "line")

    /// Stays the same, so that the app also reaches a VPN that iOS started by itself.
    static func load(_ problem: (String) -> Void) -> Line? {
        do {
            if let data = try box.load(), let line = try? JSONDecoder().decode(Line.self, from: data) { return line }
        } catch {
            // Not a new one: the VPN may be running with the old one.
            problem("The Keychain didn't give the line to the VPN part: \(error)")
            return nil
        }
        let secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        // Below the ports iOS gives out by itself.
        guard let line = Line(port: .random(in: 20_000...31_000), secret: secret) else { return nil }
        do { try box.save(JSONEncoder().encode(line)) } catch { problem("The line to the VPN part couldn't be saved: \(error)") }
        return line
    }

    static func forget() { try? box.delete() }

    static func ask(_ data: Data, _ line: Line, seconds: Int) async -> Reply {
        guard let question = try? Sealed.question(data, line) else { return .nobody("the question could not be sealed") }
        var (reasons, isSilent) = ([String](), false)
        for port in line.ports {
            switch await ask(question, line, port, seconds) {
            case .answered(let data): return .answered(data)
            // It may be someone else's port.
            case .silent: isSilent = true
            case .nobody(let reason): if !reasons.contains(reason) { reasons.append(reason) }
            }
        }
        return isSilent ? .silent : .nobody(reasons.joined(separator: ", "))
    }

    private static func ask(_ question: Data, _ line: Line, _ port: UInt16, _ seconds: Int) async -> Reply {
        let connection = NWConnection(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!, using: .insidePhone)
        let found = Mutex<(isReady: Bool, why: String?)>((false, nil))
        connection.stateUpdateHandler = { [weak connection] state in
            switch state {
            case .ready: found.withLock { $0.isReady = true }
            case .waiting(let error), .failed(let error):
                found.withLock { if !$0.isReady { $0.why = "\(error)" } }
                // Waiting would go on until someone listens.
                connection?.cancel()
            default: break
            }
        }
        connection.start(queue: .global(qos: .userInitiated))
        let limit = Task {
            try await Task.sleep(for: .seconds(seconds))
            connection.cancel()
        }
        defer {
            limit.cancel()
            connection.cancel()
        }
        let start = ContinuousClock.now
        do {
            try await connection.sendWhole(question)
            let sealed = try await connection.receiveWhole()
            return .answered(try Sealed.open(answer: sealed, to: question, line))
        } catch {
            let (isReady, why) = found.withLock { $0 }
            // Hung up at once: someone else's port.
            return isReady && start.duration(to: .now) > .seconds(seconds - 1) ? .silent : .nobody(why ?? "\(error)")
        }
    }
}

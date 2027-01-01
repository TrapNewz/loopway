import Foundation
import LoopwayCore
import NetworkExtension

/// What iOS starts. The work is done by `Engine`.
final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
    private let log = Log()
    private lazy var engine = Engine(backend: Backend(provider: self, log: log), log: log) { [log] in Herald.tell($0, in: $1, log) }
    private lazy var desk = Desk(log: log) { [weak self] in await self?.answer($0) }

    override init() {
        super.init()
        // iOS can break a socket when the routes change. Writing to it must be an error, not the
        // end of the VPN.
        signal(SIGPIPE, SIG_IGN)
        // Made here, or two threads could each make their own.
        _ = (engine, desk)
    }

    enum Problem: LocalizedError {
        case nothingStored, forgotten

        var errorDescription: String? {
            switch self {
            case .nothingStored: "Open Loopway once and connect there, so that the VPN knows what to do."
            case .forgotten: "Everything was deleted."
            }
        }
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping @Sendable ((any Error)?) -> Void) {
        let data = options?[Payload.optionKey] as? Data
        let isGoodbye = options?[Payload.forgetKey] != nil
        Task { [engine, desk, log] in
            do {
                if isGoodbye {
                    try Stored.box.delete()
                    throw Problem.forgotten
                }
                // The app hands everything over. When iOS starts the VPN by itself, the copy
                // from last time counts.
                let payload: Payload
                if let data {
                    payload = try Wire.unpack(Payload.self, from: data)
                    do { try Stored.box.save(data) } catch {
                        log.add("Could not keep a copy in the Keychain (\(error)). The VPN can't start by itself.", isError: true)
                    }
                } else {
                    guard let stored = try Stored.box.load() else { throw Problem.nothingStored }
                    var kept = try Wire.unpack(Payload.self, from: stored)
                    // Those may be weeks old, and from another place.
                    kept.latencies = [:]
                    payload = kept
                    log.add("Started by iOS")
                }
                // First, so that the app can follow the start as well.
                if let line = payload.line { desk.open(line) } else { log.add("Started without a line to the app", isError: true) }
                try await engine.start(payload)
                completionHandler(nil)
            } catch {
                // Our own errors only say something when they are written out.
                let why = LogBook.clean((error as? Problem)?.errorDescription ?? "\(error)")
                log.add("Could not start: \(why)", isError: true)
                // The log ends with this process. The app asks for it every second.
                if !isGoodbye { try? await Task.sleep(for: .seconds(3)) }
                desk.close()
                completionHandler(NSError(domain: "Loopway", code: 1, userInfo: [NSLocalizedDescriptionKey: why]))
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping @Sendable () -> Void) {
        Task { [engine, desk, log] in
            log.add("Stopped, reason \(reason.rawValue)")
            await engine.stop()
            // Time for the app to read why.
            if reason != .userInitiated { try? await Task.sleep(for: .seconds(2)) }
            desk.close()
            completionHandler()
        }
    }

    /// The way iOS offers. It hands the app an empty answer, without asking here, when the
    /// signature doesn't fit both parts. That's why there is `Desk` as well.
    override func handleAppMessage(_ data: Data, completionHandler: (@Sendable (Data?) -> Void)? = nil) {
        Task { completionHandler?(await answer(data)) }
    }

    private func answer(_ data: Data) async -> Data? {
        let answer: Answer
        do {
            switch try Wire.unpack(Request.self, from: data) {
            case .status: answer = .status(await engine.status())
            case .log(let after): answer = .log(log.after(after))
            case .measure:
                await engine.measureNow()
                answer = .done
            case .apply(let payload):
                do { try Stored.box.save(Wire.pack(payload)) } catch { log.add("Could not keep a copy in the Keychain (\(error))", isError: true) }
                if let line = payload.line { desk.open(line) }
                try await engine.apply(payload)
                answer = .done
            case .refresh(let payload):
                do { try Stored.box.save(Wire.pack(payload)) } catch { log.add("Could not keep a copy in the Keychain (\(error))", isError: true) }
                if let line = payload.line { desk.open(line) }
                try await engine.refresh(payload)
                answer = .done
            case .forget:
                try Stored.box.delete()
                log.clear()
                answer = .done
            }
        } catch {
            log.add("A request from the app failed: \(error)", isError: true)
            answer = .failed
        }
        do { return try Wire.pack(answer) } catch {
            log.add("An answer could not be packed: \(error)", isError: true)
            return nil
        }
    }
}

enum Stored {
    static let box = KeychainBox(name: "tunnel")
}

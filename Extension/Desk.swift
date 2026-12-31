import Foundation
import LoopwayCore
import Network

/// Answers the app on a port of 127.0.0.1.
///
/// iOS has a way of its own for this, but it passes nothing on when the signing profile doesn't
/// fit the IDs of app and extension, which is common after signing again. The VPN then works,
/// and the app never hears about it.
final class Desk: @unchecked Sendable {
    private let log: Log
    private let answer: @Sendable (Data) async -> Data?
    /// Everything below is only touched here.
    private let queue = DispatchQueue(label: "loopway.desk")
    private var listener: NWListener?
    private var line: Line?
    /// Conversations that go on right now.
    private var guests = 0
    private static let mostGuests = 8

    init(log: Log, answer: @escaping @Sendable (Data) async -> Data?) {
        (self.log, self.answer) = (log, answer)
    }

    func open(_ line: Line) {
        queue.async { [self] in
            guard line != self.line else { return }
            self.line = line
            listen(line, place: 0)
        }
    }

    func close() {
        queue.async { [self] in
            line = nil
            listener?.cancel()
            listener = nil
        }
    }

    private func listen(_ line: Line, place: Int) {
        listener?.cancel()
        listener = nil
        guard line == self.line else { return }
        guard place < line.ports.count else {
            log.add("No free port for the app, trying again in 10 seconds", isError: true)
            return queue.asyncAfter(deadline: .now() + 10) { [weak self] in self?.listen(line, place: 0) }
        }
        let port = line.ports[place]
        let parameters = NWParameters.insidePhone
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
        parameters.allowLocalEndpointReuse = true
        let new: NWListener
        do { new = try NWListener(using: parameters) } catch {
            log.add("Can't listen for the app: \(error)", isError: true)
            return listen(line, place: place + 1)
        }
        listener = new
        new.newConnectionHandler = { [weak self] in self?.serve($0, line) }
        new.stateUpdateHandler = { [weak self, weak new] state in
            guard let self, let new, listener === new else { return }
            switch state {
            case .ready: log.add("Listening for the app")
            case .failed(let error), .waiting(let error):
                log.add("Can't listen for the app on port \(port): \(error)", isError: true)
                listen(line, place: place + 1)
            default: break
            }
        }
        new.start(queue: queue)
    }

    private func serve(_ connection: NWConnection, _ line: Line) {
        // The app needs two or three at once. More would only be someone filling the memory.
        guard guests < Self.mostGuests else { return connection.cancel() }
        guests += 1
        connection.start(queue: .global(qos: .userInitiated))
        let limit = Task {
            // Longer than the app waits, see `RealTunnel.patience`.
            try await Task.sleep(for: .seconds(20))
            connection.cancel()
        }
        Task { [self, answer] in
            defer {
                limit.cancel()
                connection.cancel()
                queue.async { [self] in guests -= 1 }
            }
            // Whoever doesn't know the secret gets no word.
            guard let question = try? await connection.receiveWhole(most: Sealed.mostAsked), let data = try? Sealed.open(question: question, line),
                let result = await answer(data), let sealed = try? Sealed.answer(result, to: question, line)
            else { return }
            try? await connection.sendWhole(sealed)
            // The app hangs up first.
            _ = try? await connection.receiveWhole()
        }
    }
}

import CryptoKit
import Foundation
import LoopwayCore
import Network

/// What goes over the line between app and extension. Every app on the phone can reach a port
/// on 127.0.0.1, so everything is encrypted with the secret of the line: nobody else can ask,
/// answer or read along.
enum Sealed {
    enum Problem: Error { case tooLarge, wrong, old, ended }

    /// More than all servers of a provider, or a full log.
    static let most = 4 << 20
    /// The extension takes less at once: every app can send to its port, and iOS ends it at
    /// about 50 MB. All servers of a provider are well below this.
    static let mostAsked = 512 << 10
    /// Questions older than this are not answered, in case someone kept one.
    static let age: TimeInterval = 60

    static func question(_ data: Data, _ line: Line, at now: Date = .now) throws -> Data {
        let time = withUnsafeBytes(of: now.timeIntervalSince1970.bitPattern.bigEndian) { Data($0) }
        return try seal(time + data, line, for: Data("question".utf8))
    }

    static func open(question: Data, _ line: Line, at now: Date = .now) throws -> Data {
        let all = try open(question, line, for: Data("question".utf8))
        guard all.count >= 8 else { throw Problem.wrong }
        let time = Double(bitPattern: all.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        guard abs(now.timeIntervalSince1970 - time) <= age else { throw Problem.old }
        return Data(all.dropFirst(8))
    }

    /// Fits only this one question.
    static func answer(_ data: Data, to question: Data, _ line: Line) throws -> Data {
        try seal(data, line, for: Data("answer".utf8) + SHA256.hash(data: question))
    }

    static func open(answer: Data, to question: Data, _ line: Line) throws -> Data {
        try open(answer, line, for: Data("answer".utf8) + SHA256.hash(data: question))
    }

    private static func key(_ line: Line) -> SymmetricKey { SymmetricKey(data: Data(base64Encoded: line.secret.base64) ?? Data()) }

    private static func seal(_ data: Data, _ line: Line, for use: Data) throws -> Data {
        guard let sealed = try AES.GCM.seal(data, using: key(line), authenticating: use).combined else { throw Problem.wrong }
        return sealed
    }

    private static func open(_ data: Data, _ line: Line, for use: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key(line), authenticating: use)
    }
}

extension NWParameters {
    /// Only inside the phone, whatever the VPN does.
    static var insidePhone: NWParameters {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.preferNoProxies = true
        return parameters
    }
}

extension NWConnection {
    /// The length in four bytes, then the data.
    func sendWhole(_ data: Data) async throws {
        let whole = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            send(content: whole, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    func receiveWhole(most: Int = Sealed.most) async throws -> Data {
        let length = try await receive(count: 4).reduce(0) { $0 << 8 | Int($1) }
        guard length <= most else { throw Sealed.Problem.tooLarge }
        return try await receive(count: length)
    }

    private func receive(count: Int) async throws -> Data {
        var all = Data()
        while all.count < count {
            let missing = count - all.count
            all += try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, any Error>) in
                receive(minimumIncompleteLength: 1, maximumLength: min(missing, 65536)) { data, _, _, error in
                    if let data, !data.isEmpty { done.resume(returning: data) } else { done.resume(throwing: error ?? Sealed.Problem.ended) }
                }
            }
        }
        return all
    }
}

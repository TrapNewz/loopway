import Foundation
import LoopwayCore

/// The way to NextDNS. Nothing is kept: no cookies, no cache, no session after the answer.
enum NextDNSClient {
    /// Asks all of them side by side. One that fails doesn't stop the others.
    static func ask<Name: Hashable & Sendable>(_ questions: [Name: URL], key: NextDNS.Key?) async -> [Name: Result<NextDNS.Answer, NextDNS.Problem>] {
        let quiet = URLSessionConfiguration.ephemeral
        quiet.httpCookieStorage = nil
        quiet.httpShouldSetCookies = false
        quiet.urlCredentialStorage = nil
        quiet.urlCache = nil
        quiet.requestCachePolicy = .reloadIgnoringLocalCacheData
        quiet.timeoutIntervalForRequest = 15
        quiet.timeoutIntervalForResource = 25
        let session = URLSession(configuration: quiet, delegate: Redirects(areAllowed: key == nil), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return await withTaskGroup(of: (Name, Result<NextDNS.Answer, NextDNS.Problem>).self) { group in
            for (name, url) in questions { group.addTask { (name, await answer(url, key, session)) } }
            var all: [Name: Result<NextDNS.Answer, NextDNS.Problem>] = [:]
            for await (name, result) in group { all[name] = result }
            return all
        }
    }

    static func ask(_ url: URL, key: NextDNS.Key?) async -> Result<NextDNS.Answer, NextDNS.Problem> {
        await ask([0: url], key: key)[0] ?? .failure(.offline)
    }

    private static func answer(_ url: URL, _ key: NextDNS.Key?, _ session: URLSession) async -> Result<NextDNS.Answer, NextDNS.Problem> {
        var request = URLRequest(url: url)
        if let key {
            // Only ever to this one place.
            guard url.scheme == "https", url.host() == NextDNS.profilesURL.host() else { return .failure(.other("address")) }
            request.setValue(key.text, forHTTPHeaderField: "X-Api-Key")
        } else {
            request.setValue(NextDNS.testAgent, forHTTPHeaderField: "User-Agent")
        }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode else { return .failure(.other("answer")) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > NextDNS.mostBytes {
                    bytes.task.cancel()
                    return .failure(.other("answer"))
                }
            }
            return .success(NextDNS.Answer(data: data, status: status))
        } catch {
            return .failure(problem(error))
        }
    }

    /// Only the kind of error. Its text could hold more than anyone should see.
    private static func problem(_ error: any Error) -> NextDNS.Problem {
        switch (error as? URLError)?.code {
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            .other("TLS")
        default: .offline
        }
    }

    /// iOS sends the key along when it is redirected, to whoever that is. So with a key, a redirect
    /// is an answer like any other. Without one, NextDNS uses them to find out which DNS is asked.
    private final class Redirects: NSObject, URLSessionTaskDelegate, Sendable {
        private let areAllowed: Bool

        init(areAllowed: Bool) { self.areAllowed = areAllowed }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
        ) async -> URLRequest? {
            guard areAllowed, let url = request.url, url.scheme == "https", url.host()?.hasSuffix(".nextdns.io") == true else { return nil }
            return request
        }
    }
}

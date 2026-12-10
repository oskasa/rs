import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PocketRisuCore

/// Answers requests from per-route queues and records every request it receives.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    enum Reply {
        case status(Int, String)
        case fixture(Int, String)
        case failure(URLError.Code)
    }

    private let lock = NSLock()
    private var queues: [String: [Reply]] = [:]
    private(set) var requests: [URLRequest] = []

    /// key: "GET /api/model-jobs?active=1" — method, space, path with query.
    func on(_ key: String, _ replies: Reply...) {
        lock.lock(); defer { lock.unlock() }
        queues[key, default: []].append(contentsOf: replies)
    }

    var keys: [String] {
        lock.lock(); defer { lock.unlock() }
        return requests.map(Self.key(for:))
    }

    static func key(for request: URLRequest) -> String {
        let url = request.url!
        var path = url.path
        if let q = url.query { path += "?" + q }
        return "\(request.httpMethod ?? "GET") \(path)"
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = Self.key(for: request)
        let reply: Reply? = {
            lock.lock(); defer { lock.unlock() }
            requests.append(request)
            guard var q = queues[key], !q.isEmpty else { return nil }
            let r = q.removeFirst()
            queues[key] = q
            return r
        }()
        guard let reply else { throw URLError(.unsupportedURL, userInfo: [NSLocalizedDescriptionKey: "no reply for \(key)"]) }
        switch reply {
        case .failure(let code):
            throw URLError(code)
        case .status(let code, let body):
            return (Data(body.utf8), Self.response(request, code))
        case .fixture(let code, let name):
            return (try Fixture.data(name), Self.response(request, code))
        }
    }

    private static func response(_ request: URLRequest, _ code: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"])!
    }
}

enum Fixture {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw URLError(.fileDoesNotExist)
        }
        return try Data(contentsOf: url)
    }
}

/// A clock the tests can move forward.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_796_860_800)
    var now: Date { lock.lock(); defer { lock.unlock() }; return current }
    func advance(_ seconds: TimeInterval) { lock.lock(); current += seconds; lock.unlock() }
}

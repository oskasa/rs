import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ServerError: Error, Equatable, Sendable {
    case unreachable, notPocketRisu, wrongPassword, passwordNotSet, http(Int), decoding
}

/// Read-only client for the PocketRisu server.
///
/// It only ever calls `GET /api/test_auth`, `POST /api/login`, `POST /api/token/refresh`,
/// `GET /api/model-jobs?active=1` and `GET /api/model-jobs/:id`. Writing is left to the
/// PocketRisu web page, so this client can never take the write lock or change data.
public actor ServerClient {
    /// Server tokens live 5 minutes; refresh a minute early.
    static let tokenRefreshAge: TimeInterval = 240

    private let baseURL: URL
    private let password: String?
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date
    private var token: String?
    private var tokenIssuedAt: Date?

    public init(baseURL: URL, password: String?, transport: HTTPTransport,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.baseURL = baseURL
        self.password = password
        self.transport = transport
        self.now = now
    }

    // MARK: Public API

    /// Checks that a PocketRisu server answers at `baseURL`. Needs no password.
    public func probe() async throws {
        let (data, response) = try await send(makeRequest("GET", "/api/test_auth"))
        guard response.statusCode == 200,
              let object = Self.jsonObject(data),
              object["status"] is String
        else { throw ServerError.notPocketRisu }
    }

    /// Logs in once with the stored password.
    public func verifyPassword() async throws {
        try await login()
    }

    /// Running main generation jobs (aux jobs are relay-only and never recovered by the page).
    public func activeMainJobs() async throws -> [ModelJob] {
        guard let data = try await authorized("/api/model-jobs?active=1", allowNotFound: false) else { return [] }
        struct List: Decodable { let jobs: [ModelJob] }
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw ServerError.decoding }
        return list.jobs.filter { $0.kind == nil || $0.kind == "main" }
    }

    /// One job, or nil when the server no longer knows it (404).
    public func job(id: String) async throws -> ModelJob? {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let data = try await authorized("/api/model-jobs/\(encoded)", allowNotFound: true) else { return nil }
        guard let job = try? JSONDecoder().decode(ModelJob.self, from: data) else { throw ServerError.decoding }
        return job
    }

    // MARK: Auth

    private func login() async throws {
        guard let password, !password.isEmpty else { throw ServerError.wrongPassword }
        var request = makeRequest("POST", "/api/login")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["password": password])
        let (data, response) = try await send(request)
        if response.statusCode == 200, let token = Self.jsonObject(data)?["token"] as? String {
            store(token)
            return
        }
        switch Self.errorMessage(data) {
        case "Password not set": throw ServerError.passwordNotSet
        case "Password incorrect": throw ServerError.wrongPassword
        default: throw ServerError.http(response.statusCode)
        }
    }

    /// Refresh first (cheap, accepts an expired token); log in again if that fails.
    private func renewToken() async throws {
        if let token {
            var request = makeRequest("POST", "/api/token/refresh")
            request.setValue(token, forHTTPHeaderField: "risu-auth")
            if let reply = try? await send(request),
               reply.1.statusCode == 200,
               let fresh = Self.jsonObject(reply.0)?["token"] as? String {
                store(fresh)
                return
            }
        }
        try await login()
    }

    private func ensureToken() async throws {
        guard token != nil, let issued = tokenIssuedAt else {
            try await login()
            return
        }
        if now().timeIntervalSince(issued) > Self.tokenRefreshAge {
            try await renewToken()
        }
    }

    private func store(_ token: String) {
        self.token = token
        tokenIssuedAt = now()
    }

    // MARK: Requests

    private func authorized(_ path: String, allowNotFound: Bool) async throws -> Data? {
        try await ensureToken()
        var (data, response) = try await send(authRequest(path))
        if Self.isAuthFailure(response, data) {
            try await renewToken()
            (data, response) = try await send(authRequest(path))
        }
        if allowNotFound && response.statusCode == 404 { return nil }
        guard (200..<300).contains(response.statusCode) else { throw ServerError.http(response.statusCode) }
        return data
    }

    private func authRequest(_ path: String) -> URLRequest {
        var request = makeRequest("GET", path)
        request.setValue(token, forHTTPHeaderField: "risu-auth")
        return request
    }

    private func makeRequest(_ method: String, _ path: String) -> URLRequest {
        let root = baseURL.absoluteString.hasSuffix("/") ? String(baseURL.absoluteString.dropLast()) : baseURL.absoluteString
        var request = URLRequest(url: URL(string: root + path)!)
        request.httpMethod = method
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.send(request)
        } catch is URLError {
            throw ServerError.unreachable
        }
    }

    // MARK: Parsing

    private static let authFailureMessages: Set<String> = [
        "Token Expired", "Invalid Signature", "No auth header", "Unsupported Algorithm",
    ]

    static func isAuthFailure(_ response: HTTPURLResponse, _ data: Data) -> Bool {
        if response.statusCode == 401 { return true }
        guard response.statusCode == 400, let message = errorMessage(data) else { return false }
        return authFailureMessages.contains(message)
    }

    static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func errorMessage(_ data: Data) -> String? {
        jsonObject(data)?["error"] as? String
    }
}

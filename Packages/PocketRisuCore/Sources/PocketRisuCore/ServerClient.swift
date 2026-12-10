import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ServerError: Error, Equatable, Sendable {
    case unreachable, notPocketRisu, wrongPassword, passwordNotSet, http(Int), decoding
}

/// Read-only client for the PocketRisu server. (Stub — implemented in the next commit.)
public actor ServerClient {
    public init(baseURL: URL, password: String?, transport: HTTPTransport,
                now: @escaping @Sendable () -> Date = Date.init) {}

    public func probe() async throws { throw ServerError.http(-1) }
    public func verifyPassword() async throws { throw ServerError.http(-1) }
    public func activeMainJobs() async throws -> [ModelJob] { throw ServerError.http(-1) }
    public func job(id: String) async throws -> ModelJob? { throw ServerError.http(-1) }
}

import Foundation

public enum DiscoveryResult: Equatable, Sendable {
    case jobs([ModelJob])
    case none
    case unreachable
}

/// Finds the jobs to watch when the app goes to the background. (Stub — implemented in the next commit.)
public enum JobDiscovery {
    public static let defaultRetryDelays: [Duration] = [.seconds(2), .seconds(3), .seconds(5), .seconds(5), .seconds(5)]

    public static func discover(retryDelays: [Duration] = defaultRetryDelays,
                                sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
                                fetch: @Sendable () async throws -> [ModelJob]) async -> DiscoveryResult {
        .none
    }
}

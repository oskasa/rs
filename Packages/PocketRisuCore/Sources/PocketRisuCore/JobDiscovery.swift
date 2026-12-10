import Foundation

public enum DiscoveryResult: Equatable, Sendable {
    case jobs([ModelJob])
    case none
    case unreachable
}

/// Finds the jobs to watch when the app goes to the background.
///
/// Errors are retried (Wi-Fi → LTE hand-offs, Tailscale reconnecting) for the length of
/// the delays, which fit inside iOS's background-task window. An empty answer gets one
/// more try, because the page may still be creating the job the user just sent.
public enum JobDiscovery {
    public static let defaultRetryDelays: [Duration] = [.seconds(2), .seconds(3), .seconds(5), .seconds(5), .seconds(5)]

    public static func discover(retryDelays: [Duration] = defaultRetryDelays,
                                sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
                                fetch: @Sendable () async throws -> [ModelJob]) async -> DiscoveryResult {
        var serverAnswered = false
        for attempt in 0...retryDelays.count {
            if Task.isCancelled { return .none }
            if attempt > 0 { await sleep(retryDelays[attempt - 1]) }
            do {
                let jobs = try await fetch()
                if !jobs.isEmpty { return .jobs(jobs) }
                if serverAnswered { return .none }
                serverAnswered = true
            } catch {
                continue
            }
        }
        return serverAnswered ? .none : .unreachable
    }
}

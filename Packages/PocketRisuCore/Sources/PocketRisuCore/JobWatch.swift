import Foundation

public enum StopReason: Equatable, Sendable { case allFinished, timedOut }

public enum JobWatchEvent: Equatable, Sendable {
    case notifyDone(id: String)
    case notifyFailed(id: String)
    case stop(reason: StopReason)
}

/// Decides when to notify and when to stop while the app watches jobs in the background.
/// (Stub — implemented in the next commit.)
public struct JobWatch: Sendable {
    public init(tracked: [String], startedAt: Date, alreadyNotified: Set<String>, maxDuration: TimeInterval = 3900) {}

    public mutating func apply(_ results: [String: Result<ModelJob?, Error>], at: Date) -> [JobWatchEvent] { [] }
    public var isFinished: Bool { false }
    public var notifiedIDs: Set<String> { [] }
}

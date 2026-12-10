import Foundation

public enum StopReason: Equatable, Sendable { case allFinished, timedOut, serverUnreachable }

public enum JobWatchEvent: Equatable, Sendable {
    case notifyDone(id: String)
    case notifyFailed(id: String)
    case stop(reason: StopReason)
}

/// Decides when to notify and when to stop while the app watches jobs in the background.
/// Pure state: the caller polls the server and feeds results in.
public struct JobWatch: Sendable {
    private var pending: [String]
    private let startedAt: Date
    private let maxDuration: TimeInterval
    private var notified: Set<String>
    private var finished = false
    private let serverLossLimit: TimeInterval
    private var lastContact: Date

    public init(tracked: [String], startedAt: Date, alreadyNotified: Set<String>, maxDuration: TimeInterval = 3900,
                serverLossLimit: TimeInterval = 300) {
        var seen = Set<String>()
        pending = tracked.filter { seen.insert($0).inserted }
        self.startedAt = startedAt
        self.maxDuration = maxDuration
        self.serverLossLimit = serverLossLimit
        lastContact = startedAt
        notified = alreadyNotified
    }

    public var isFinished: Bool { finished }
    public var notifiedIDs: Set<String> { notified }

    /// Feeds one round of poll results. A missing key or a failed poll means "no news" —
    /// a short outage never ends the watch. It ends when every job is finished, when the
    /// server has not answered for `serverLossLimit`, or after `maxDuration`.
    public mutating func apply(_ results: [String: Result<ModelJob?, Error>], at time: Date) -> [JobWatchEvent] {
        guard !finished else { return [] }
        var events: [JobWatchEvent] = []

        let heardFromServer = pending.contains { id in
            if case .success? = results[id] { return true }
            return false
        }
        if heardFromServer { lastContact = time }

        for id in pending {
            guard case .success(let job)? = results[id] else { continue }
            let outcome: JobWatchEvent?
            switch job?.status {
            case nil, .failed?: outcome = .notifyFailed(id: id)   // nil: the server lost the job
            case .done?: outcome = .notifyDone(id: id)
            case .aborted?: outcome = nil
            case .running?, .other?: continue
            }
            pending.removeAll { $0 == id }
            if let outcome, !notified.contains(id) {
                notified.insert(id)
                events.append(outcome)
            }
        }

        if pending.isEmpty {
            finished = true
            events.append(.stop(reason: .allFinished))
        } else if time.timeIntervalSince(lastContact) > serverLossLimit {
            finished = true
            events.append(.stop(reason: .serverUnreachable))
        } else if time.timeIntervalSince(startedAt) > maxDuration {
            finished = true
            events.append(.stop(reason: .timedOut))
        }
        return events
    }
}

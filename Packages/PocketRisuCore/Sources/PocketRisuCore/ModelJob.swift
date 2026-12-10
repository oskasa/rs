import Foundation

/// A server-side generation job, as `GET /api/model-jobs*` returns it (PocketRisu model-jobs.cjs `rowToJson`).
public struct ModelJob: Decodable, Identifiable, Equatable, Sendable {
    public enum Status: Equatable, Sendable, Decodable {
        case running, done, failed, aborted
        case other(String)

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            switch raw {
            case "running": self = .running
            case "done": self = .done
            case "failed": self = .failed
            case "aborted": self = .aborted
            default: self = .other(raw)
            }
        }
    }

    public let id: String
    public let kind: String?
    public let status: Status
    public let chatId: String?

    public init(id: String, kind: String? = "main", status: Status, chatId: String? = nil) {
        self.id = id
        self.kind = kind
        self.status = status
        self.chatId = chatId
    }

    public var isTerminal: Bool {
        switch status {
        case .done, .failed, .aborted: return true
        case .running, .other: return false
        }
    }
}

import Foundation

/// Turns what the user typed into a PocketRisu server base URL.
public enum ServerAddress {
    public static let defaultPort = 6001

    /// - Adds `http://` when no scheme is given.
    /// - Adds `:6001` for plain http without a port.
    /// - Drops any path, query or fragment.
    /// - Returns nil for empty input or input without a host.
    public static func normalize(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "http://" + trimmed
        guard var parts = URLComponents(string: withScheme),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty
        else { return nil }
        parts.scheme = scheme
        if scheme == "http" && parts.port == nil { parts.port = defaultPort }
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        parts.user = nil
        parts.password = nil
        return parts.url
    }
}

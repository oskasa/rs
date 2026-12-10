import Foundation
import Security
import PocketRisuCore

/// Saved server addresses (UserDefaults) and the PocketRisu password (Keychain).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private static let urlKey = "server.url"
    private static let recentKey = "server.recent"
    private let defaults = UserDefaults.standard

    @Published var serverURL: URL? {
        didSet { defaults.set(serverURL?.absoluteString, forKey: Self.urlKey) }
    }

    @Published private(set) var recentURLs: [URL]

    @Published private(set) var hasPassword: Bool

    private init() {
        serverURL = defaults.string(forKey: Self.urlKey).flatMap(URL.init(string:))
        recentURLs = (defaults.stringArray(forKey: Self.recentKey) ?? []).compactMap(URL.init(string:))
        hasPassword = Keychain.load(account: Keychain.passwordAccount) != nil
    }

    var password: String? {
        get { Keychain.load(account: Keychain.passwordAccount) }
        set {
            if let newValue, !newValue.isEmpty {
                Keychain.save(newValue, account: Keychain.passwordAccount)
            } else {
                Keychain.delete(account: Keychain.passwordAccount)
            }
            hasPassword = newValue?.isEmpty == false
        }
    }

    /// Makes `url` the current server and moves it to the front of the recent list (max 3).
    func select(_ url: URL) {
        recentURLs = Array(([url] + recentURLs.filter { $0 != url }).prefix(3))
        defaults.set(recentURLs.map(\.absoluteString), forKey: Self.recentKey)
        serverURL = url
    }

    func forgetCurrentServer() {
        serverURL = nil
    }

    func makeClient(for url: URL? = nil) -> ServerClient? {
        guard let base = url ?? serverURL else { return nil }
        return ServerClient(baseURL: base, password: password, transport: URLSessionTransport())
    }
}

extension ServerError {
    var koreanMessage: String {
        switch self {
        case .unreachable: return "서버에 연결할 수 없어요. 노트북의 PocketRisu와 Tailscale이 켜져 있는지 확인해 주세요."
        case .notPocketRisu: return "PocketRisu 서버가 아닌 것 같아요. 주소와 포트를 확인해 주세요."
        case .wrongPassword: return "비밀번호가 맞지 않아요."
        case .passwordNotSet: return "서버에 비밀번호가 아직 없어요. 먼저 PocketRisu 화면에서 비밀번호를 만들어 주세요."
        case .http(let code): return "서버 오류 (\(code))"
        case .decoding: return "서버 응답을 읽지 못했어요."
        }
    }
}

enum Keychain {
    static let service = "app.pocketrisu.ios"
    static let passwordAccount = "server.password"

    static func save(_ value: String, account: String) {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(value.utf8),
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

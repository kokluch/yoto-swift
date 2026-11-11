import Foundation
import Security
import Synchronization

public protocol TokenPersistence: Sendable {
    func load() throws -> TokenSet?
    func save(_ tokens: TokenSet) throws
    func delete() throws
}

/// Stores the token set as JSON in a generic password item of the user's keychain.
public struct KeychainTokenPersistence: TokenPersistence {
    private let service: String
    private let account: String

    public init(service: String, account: String = "yoto-tokens") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public func load() throws -> TokenSet? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return nil }
            return try JSONDecoder().decode(TokenSet.self, from: data)
        case errSecItemNotFound:
            return nil
        default:
            throw YotoAPIError.keychain(status)
        }
    }

    public func save(_ tokens: TokenSet) throws {
        let data = try JSONEncoder().encode(tokens)
        let updateStatus = SecItemUpdate(
            baseQuery as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var query = baseQuery
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw YotoAPIError.keychain(addStatus) }
        default:
            throw YotoAPIError.keychain(updateStatus)
        }
    }

    public func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw YotoAPIError.keychain(status)
        }
    }
}

/// Keeps tokens in memory only; for previews and tests.
public final class InMemoryTokenPersistence: TokenPersistence {
    private let storage: Mutex<TokenSet?>

    public init(_ tokens: TokenSet? = nil) {
        storage = Mutex(tokens)
    }

    public func load() throws -> TokenSet? {
        storage.withLock { $0 }
    }

    public func save(_ tokens: TokenSet) throws {
        storage.withLock { $0 = tokens }
    }

    public func delete() throws {
        storage.withLock { $0 = nil }
    }
}

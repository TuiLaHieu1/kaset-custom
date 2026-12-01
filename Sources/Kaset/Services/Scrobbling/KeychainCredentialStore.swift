import Foundation
import Security

// MARK: - KeychainCredentialStore

/// Thin Keychain wrapper for storing scrobbling service credentials.
/// Uses `kSecClassGenericPassword` with `kSecAttrAccessibleAfterFirstUnlock`.
@MainActor
final class KeychainCredentialStore {
    private let servicePrefix: String

    #if DEBUG
        private static var usesDebugFileStorage: Bool {
            ProcessInfo.processInfo.environment["KASET_DEBUG_COOKIE_STORAGE"] != "keychain"
        }

        private var debugCredentialsFileURL: URL? {
            guard let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first else {
                return nil
            }
            let dir = appSupport.appendingPathComponent("Kaset", isDirectory: true)
            let sanitizedPrefix = self.servicePrefix.replacingOccurrences(of: "/", with: "_")
            return dir.appendingPathComponent("scrobbling-\(sanitizedPrefix).json")
        }

        private func loadDebugStore() -> [String: String] {
            guard let url = self.debugCredentialsFileURL,
                  let data = try? Data(contentsOf: url),
                  let dict = try? JSONDecoder().decode([String: String].self, from: data)
            else {
                return [:]
            }
            return dict
        }

        private func writeDebugStore(_ dict: [String: String]) throws {
            guard let url = self.debugCredentialsFileURL else {
                throw KeychainError.encodingFailed
            }
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if dict.isEmpty {
                try? FileManager.default.removeItem(at: url)
            } else {
                let data = try JSONEncoder().encode(dict)
                try data.write(to: url, options: .atomic)
            }
        }
    #endif

    /// Creates a credential store with the given service prefix.
    /// - Parameter servicePrefix: Prefix for Keychain entries (default: "com.sertacozercan.Kaset").
    init(servicePrefix: String = "com.sertacozercan.Kaset") {
        self.servicePrefix = servicePrefix
    }

    // MARK: - Public API

    /// Saves the Last.fm session key to Keychain.
    func saveLastFMSessionKey(_ sessionKey: String) throws {
        try self.save(key: "lastFMSessionKey", value: sessionKey)
    }

    /// Retrieves the stored Last.fm session key, if any.
    func getLastFMSessionKey() -> String? {
        self.get(key: "lastFMSessionKey")
    }

    /// Saves the Last.fm username to Keychain.
    func saveLastFMUsername(_ username: String) throws {
        try self.save(key: "lastFMUsername", value: username)
    }

    /// Retrieves the stored Last.fm username, if any.
    func getLastFMUsername() -> String? {
        self.get(key: "lastFMUsername")
    }

    /// Removes all Last.fm credentials from Keychain.
    func removeLastFMCredentials() {
        self.delete(key: "lastFMSessionKey")
        self.delete(key: "lastFMUsername")
    }

    // MARK: - Private Helpers

    private func save(key: String, value: String) throws {
        #if DEBUG
            if Self.usesDebugFileStorage {
                var store = self.loadDebugStore()
                store[key] = value
                try self.writeDebugStore(store)
                return
            }
        #endif

        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        let account = "\(self.servicePrefix).\(key)"

        // Try to update existing item first
        let updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: self.servicePrefix,
        ]

        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = SecItemUpdate(updateQuery as CFDictionary, updateAttributes as CFDictionary)

        if updateStatus == errSecItemNotFound {
            // Item doesn't exist, add it
            var addQuery = updateQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.saveFailed(status: addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.saveFailed(status: updateStatus)
        }
    }

    private func get(key: String) -> String? {
        #if DEBUG
            if Self.usesDebugFileStorage {
                return self.loadDebugStore()[key]
            }
        #endif

        let account = "\(self.servicePrefix).\(key)"

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: self.servicePrefix,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8)
        else {
            return nil
        }

        return value
    }

    private func delete(key: String) {
        #if DEBUG
            if Self.usesDebugFileStorage {
                var store = self.loadDebugStore()
                store.removeValue(forKey: key)
                try? self.writeDebugStore(store)
                return
            }
        #endif

        let account = "\(self.servicePrefix).\(key)"

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: self.servicePrefix,
        ]

        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - KeychainError

/// Errors that can occur during Keychain operations.
enum KeychainError: Error, LocalizedError {
    case encodingFailed
    case saveFailed(status: OSStatus)

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            "Failed to encode value for Keychain storage."
        case let .saveFailed(status):
            "Keychain save failed with status: \(status)"
        }
    }
}

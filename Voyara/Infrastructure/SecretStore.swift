import Foundation
import Security

import Foundation
import Combine
import Security

/// Small credential storage boundary. Production uses Keychain; tests use the
/// in-memory implementation below and never need a real API key.
protocol SecretStore {
    func read(account: String) throws -> String?
    func write(_ value: String, account: String) throws
    func delete(account: String) throws
}

/// Keychain failures are typed without exposing secret values in diagnostics.
enum SecretStoreError: LocalizedError, Equatable {
    case unexpectedStatus(OSStatus)
    case invalidValue

    var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status):
            return String(localized: "Secure storage failed (status \(status)).")
        case .invalidValue:
            return String(localized: "The stored secret is invalid.")
        }
    }
}

/// Generic-password Keychain adapter scoped by service and account.
struct KeychainSecretStore: SecretStore {
    let service: String

    init(service: String = Bundle.main.bundleIdentifier ?? "space.chenkai.Voyara") {
        // Bundle-scoped service names keep Voyara's credential namespace
        // separate from other apps using the generic-password class.
        self.service = service
    }

    func read(account: String) throws -> String? {
        // Return nil for a missing credential so first-run settings can show the
        // demo provider without treating absence as an operational failure.
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        // Keychain absence is a normal first-run state, not an error to show in
        // the settings alert.
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SecretStoreError.unexpectedStatus(status) }
        guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            throw SecretStoreError.invalidValue
        }
        return value
    }

    func write(_ value: String, account: String) throws {
        // Update an existing item when present, otherwise insert it. This keeps
        // the account stable across provider/model changes.
        guard !value.isEmpty else { throw SecretStoreError.invalidValue }
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        // Update first avoids creating duplicate account records when a user
        // rotates a key.
        if updateStatus == errSecItemNotFound {
            var insertQuery = query
            insertQuery[kSecValueData as String] = data
            let insertStatus = SecItemAdd(insertQuery as CFDictionary, nil)
            guard insertStatus == errSecSuccess else { throw SecretStoreError.unexpectedStatus(insertStatus) }
        } else if updateStatus != errSecSuccess {
            throw SecretStoreError.unexpectedStatus(updateStatus)
        }
    }

    func delete(account: String) throws {
        // Deleting an absent item is idempotent, which simplifies disconnect.
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecretStoreError.unexpectedStatus(status)
        }
    }
}

/// Reference-backed fake that behaves like a tiny Keychain for tests.
struct InMemorySecretStore: SecretStore {
    private let storage: Storage

    init() {
        storage = Storage()
    }

    func read(account: String) throws -> String? {
        storage.values[account]
    }

    func write(_ value: String, account: String) throws {
        storage.values[account] = value
    }

    func delete(account: String) throws {
        storage.values[account] = nil
    }

    private final class Storage {
        // A reference-backed box lets the value-type facade share mutations in
        // tests while preserving the production protocol shape.
        var values: [String: String] = [:]
    }
}

// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Security

public enum TokenError: Error, CustomStringConvertible {
    case keychain(OSStatus, String)
    case decoding

    public var description: String {
        switch self {
        case .keychain(let status, let operation):
            return "Keychain \(operation) failed (OSStatus \(status))"
        case .decoding:
            return "could not decode token data from Keychain"
        }
    }
}

/// Stores the API bearer token in the Login Keychain under
/// `com.recall.api` / `default`. Generates a 32-byte token (base64-url
/// encoded) on first use.
public struct TokenStore: Sendable {
    public static let defaultService = "com.recall.api"
    public static let defaultAccount = "default"

    public let service: String
    public let account: String

    public init(service: String = TokenStore.defaultService, account: String = TokenStore.defaultAccount) {
        self.service = service
        self.account = account
    }

    /// Return the existing token. Nil if the entry is absent.
    public func get() throws -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        // Allow lookup on background threads.
        query[kSecUseDataProtectionKeychain as String] = false

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data,
                let token = String(data: data, encoding: .utf8)
            else { throw TokenError.decoding }
            return token
        case errSecItemNotFound:
            return nil
        default:
            throw TokenError.keychain(status, "get")
        }
    }

    /// Add or update the token entry.
    public func set(_ token: String) throws {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess { return }

        if updateStatus == errSecItemNotFound {
            var addAttrs = query
            addAttrs[kSecValueData as String] = data
            let addStatus = SecItemAdd(addAttrs as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw TokenError.keychain(addStatus, "add")
            }
            return
        }
        throw TokenError.keychain(updateStatus, "update")
    }

    /// Remove the token entry. Idempotent.
    public func delete() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            throw TokenError.keychain(status, "delete")
        }
    }

    /// Read the existing token, or generate + persist a fresh one.
    public func ensureExists() throws -> String {
        if let existing = try get() { return existing }
        let token = TokenStore.generate()
        try set(token)
        return token
    }

    /// Generate a 32-byte base64url-encoded token. ~43 chars.
    public static func generate() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncoded
    }
}

extension Data {
    fileprivate var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

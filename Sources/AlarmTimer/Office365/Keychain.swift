import Foundation
import Security

/// Small strings (the Office 365 refresh token) kept in the user's keychain.
struct Keychain {
    let service: String

    func string(for account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Stores the value (updating it in place, so a failed write never loses the old one), or removes it when nil.
    /// (Locking it to "this Mac, while unlocked" needs the data protection keychain, which macOS only allows for apps
    /// signed with a developer identity; this ad hoc signed app gets errSecMissingEntitlement, so it uses the login keychain.)
    @discardableResult
    func set(_ value: String?, for account: String) -> Bool {
        guard let value else {
            let status = SecItemDelete(baseQuery(account) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(baseQuery(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(baseQuery(account).merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        if status != errSecSuccess { NSLog("Alarm Timer: couldn't save to the keychain (status \(status))") }
        return status == errSecSuccess
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

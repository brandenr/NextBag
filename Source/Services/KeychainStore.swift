import Foundation
import OSLog
import Security

/// A small wrapper over the Keychain for service keys. Items sync through
/// iCloud Keychain, so a key entered on one device reaches the others.
struct KeychainStore: Sendable {
  var service = "com.goplaysoftware.nextbag.keys"
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Keychain")

  private func baseQuery(_ account: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account,
      kSecAttrSynchronizable: kCFBooleanTrue as Any,
      kSecUseDataProtectionKeychain: kCFBooleanTrue as Any,
    ]
  }

  func string(for account: String) -> String? {
    var query = baseQuery(account)
    query[kSecReturnData] = kCFBooleanTrue
    query[kSecMatchLimit] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess, let data = result as? Data else {
      if status != errSecItemNotFound {
        Self.logger.error("Keychain read failed: \(status, privacy: .public)")
      }
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  /// Saves the value, or removes it when empty. Returns whether it worked.
  @discardableResult
  func set(_ value: String, for account: String) -> Bool {
    let query = baseQuery(account)
    SecItemDelete(query as CFDictionary)
    guard !value.isEmpty else { return true }
    var item = query
    item[kSecValueData] = Data(value.utf8)
    item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
    let status = SecItemAdd(item as CFDictionary, nil)
    if status != errSecSuccess {
      Self.logger.error("Keychain save failed: \(status, privacy: .public)")
    }
    return status == errSecSuccess
  }
}

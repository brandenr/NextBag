import Foundation
import OSLog
import Security

/// A small wrapper over the Keychain for service keys. Items sync through
/// iCloud Keychain, so a key entered on one device reaches the others.
nonisolated struct KeychainStore: Sendable {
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

  /// What a Keychain read found.
  nonisolated enum Read: Equatable, Sendable {
    case value(String)
    /// No such item: never saved, or removed (here or on another device).
    case missing
    /// The Keychain didn't answer, for example while the device is locked.
    case failed
  }

  func string(for account: String) -> String? {
    if case .value(let value) = read(account) { return value }
    return nil
  }

  func read(_ account: String) -> Read {
    var query = baseQuery(account)
    query[kSecReturnData] = kCFBooleanTrue
    query[kSecMatchLimit] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return .missing }
    guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
      Self.logger.error("Keychain read failed: \(status, privacy: .public)")
      return .failed
    }
    return .value(value)
  }

  /// Saves the value, or removes it when empty. Returns whether it worked.
  /// An existing item is updated in place, so a failed save leaves the old
  /// value rather than none.
  @discardableResult
  func set(_ value: String, for account: String) -> Bool {
    let query = baseQuery(account)
    guard !value.isEmpty else {
      let status = SecItemDelete(query as CFDictionary)
      if status != errSecSuccess, status != errSecItemNotFound {
        Self.logger.error("Keychain delete failed: \(status, privacy: .public)")
      }
      return status == errSecSuccess || status == errSecItemNotFound
    }
    let attributes: [CFString: Any] = [
      kSecValueData: Data(value.utf8),
      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
    ]
    var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
    }
    if status != errSecSuccess {
      Self.logger.error("Keychain save failed: \(status, privacy: .public)")
    }
    return status == errSecSuccess
  }
}

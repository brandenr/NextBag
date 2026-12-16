import Foundation
import Observation

/// The keys outside services need, and the services built from them. Lives
/// in the environment; changing a key rebuilds the services at once.
@MainActor
@Observable
final class ServiceSettings {
  static let rebrickableAccount = "rebrickable-api-key"
  static let bricksetAccount = "brickset-api-key"

  private(set) var rebrickableKey: String
  private(set) var bricksetKey: String
  private(set) var services: AppServices
  @ObservationIgnored private let keychain: KeychainStore
  /// Accounts whose key in use couldn't be saved to the Keychain, so the
  /// Keychain doesn't hold it and mustn't replace it.
  @ObservationIgnored private var accountsOnlyInMemory: Set<String> = []

  init(keychain: KeychainStore = KeychainStore()) {
    self.keychain = keychain
    let rebrickable = keychain.string(for: Self.rebrickableAccount) ?? ""
    let brickset = keychain.string(for: Self.bricksetAccount) ?? ""
    rebrickableKey = rebrickable
    bricksetKey = brickset
    services = .live(rebrickableKey: rebrickable, bricksetKey: brickset)
  }

  var hasRebrickableKey: Bool { !rebrickableKey.isEmpty }
  var hasBricksetKey: Bool { !bricksetKey.isEmpty }

  /// Saves the key (or clears it when empty) and returns whether the
  /// Keychain took it. The services switch over even if it didn't, for now.
  @discardableResult
  func setRebrickableKey(_ key: String) -> Bool {
    guard let result = store(key, account: Self.rebrickableAccount) else { return false }
    rebrickableKey = result.trimmed
    rebuildServices()
    return result.saved
  }

  /// Saves the Brickset key (or clears it when empty), like `setRebrickableKey`.
  @discardableResult
  func setBricksetKey(_ key: String) -> Bool {
    guard let result = store(key, account: Self.bricksetAccount) else { return false }
    bricksetKey = result.trimmed
    rebuildServices()
    return result.saved
  }

  /// Picks up keys saved or removed on another device, which arrive
  /// through iCloud Keychain while the app is running. Call when the app
  /// becomes active. A read the Keychain refuses (it can for a moment, as
  /// when the device is locked) changes nothing.
  func reloadFromKeychain() {
    var changed = false
    if let stored = storedKey(Self.rebrickableAccount), stored != rebrickableKey {
      rebrickableKey = stored
      changed = true
    }
    if let stored = storedKey(Self.bricksetAccount), stored != bricksetKey {
      bricksetKey = stored
      changed = true
    }
    if changed { rebuildServices() }
  }

  // MARK: Helpers

  /// Writes a trimmed key to the Keychain. Nil when nothing should change:
  /// a key that couldn't be removed is still stored, so keep showing it.
  private func store(_ key: String, account: String) -> (trimmed: String, saved: Bool)? {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    let saved = keychain.set(trimmed, for: account)
    guard saved || !trimmed.isEmpty else { return nil }
    if saved {
      accountsOnlyInMemory.remove(account)
    } else {
      accountsOnlyInMemory.insert(account)
    }
    return (trimmed, saved)
  }

  /// The Keychain's value for an account, "" when it has none, or nil when
  /// it can't be read or the key in use exists only in memory.
  private func storedKey(_ account: String) -> String? {
    guard !accountsOnlyInMemory.contains(account) else { return nil }
    switch keychain.read(account) {
    case .value(let value): return value
    case .missing: return ""
    case .failed: return nil
    }
  }

  private func rebuildServices() {
    services = .live(rebrickableKey: rebrickableKey, bricksetKey: bricksetKey)
  }
}

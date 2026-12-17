import Foundation
import Observation

/// A service that needs the user's own API key.
public nonisolated enum ServiceKey: String, CaseIterable, Identifiable, Sendable {
  /// Set details and parts lists.
  case rebrickable
  /// Instruction booklets.
  case brickset

  public var id: Self { self }

  /// The Keychain account the key is saved under. Saved on devices: never change one.
  var account: String {
    switch self {
    case .rebrickable: "rebrickable-api-key"
    case .brickset: "brickset-api-key"
    }
  }
}

/// The keys outside services need, and the services built from them. Lives
/// in the environment; changing a key rebuilds the services at once.
@Observable
public final class ServiceSettings {
  public private(set) var rebrickableKey: String
  public private(set) var bricksetKey: String
  public private(set) var services: AppServices
  @ObservationIgnored private let keychain: KeychainStore
  /// Services whose key in use couldn't be saved to the Keychain, so the
  /// Keychain doesn't hold it and mustn't replace it.
  @ObservationIgnored private var keysOnlyInMemory: Set<ServiceKey> = []

  public convenience init() {
    self.init(keychain: KeychainStore())
  }

  init(keychain: KeychainStore) {
    self.keychain = keychain
    let rebrickable = keychain.string(for: ServiceKey.rebrickable.account) ?? ""
    let brickset = keychain.string(for: ServiceKey.brickset.account) ?? ""
    rebrickableKey = rebrickable
    bricksetKey = brickset
    services = .live(rebrickableKey: rebrickable, bricksetKey: brickset)
  }

  /// The key in use for a service, "" when there's none.
  public func key(for service: ServiceKey) -> String {
    switch service {
    case .rebrickable: rebrickableKey
    case .brickset: bricksetKey
    }
  }

  public func hasKey(_ service: ServiceKey) -> Bool { !key(for: service).isEmpty }
  public var hasRebrickableKey: Bool { hasKey(.rebrickable) }
  public var hasBricksetKey: Bool { hasKey(.brickset) }

  /// Saves the key (or clears it when empty) and returns whether the
  /// Keychain took it. The services switch over even if it didn't, for now.
  @discardableResult
  public func setKey(_ key: String, for service: ServiceKey) -> Bool {
    guard let result = store(key, for: service) else { return false }
    use(result.trimmed, for: service)
    rebuildServices()
    return result.saved
  }

  /// Picks up keys saved or removed on another device, which arrive
  /// through iCloud Keychain while the app is running. Call when the app
  /// becomes active. A read the Keychain refuses (it can for a moment, as
  /// when the device is locked) changes nothing.
  public func reloadFromKeychain() {
    var changed = false
    for service in ServiceKey.allCases {
      if let stored = storedKey(service), stored != key(for: service) {
        use(stored, for: service)
        changed = true
      }
    }
    if changed { rebuildServices() }
  }

  // MARK: Helpers

  private func use(_ key: String, for service: ServiceKey) {
    switch service {
    case .rebrickable: rebrickableKey = key
    case .brickset: bricksetKey = key
    }
  }

  /// Writes a trimmed key to the Keychain. Nil when nothing should change:
  /// a key that couldn't be removed is still stored, so keep showing it.
  private func store(_ key: String, for service: ServiceKey) -> (trimmed: String, saved: Bool)? {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    let saved = keychain.set(trimmed, for: service.account)
    guard saved || !trimmed.isEmpty else { return nil }
    if saved {
      keysOnlyInMemory.remove(service)
    } else {
      keysOnlyInMemory.insert(service)
    }
    return (trimmed, saved)
  }

  /// The Keychain's value for a service, "" when it has none, or nil when
  /// it can't be read or the key in use exists only in memory.
  private func storedKey(_ service: ServiceKey) -> String? {
    guard !keysOnlyInMemory.contains(service) else { return nil }
    switch keychain.read(service.account) {
    case .value(let value): return value
    case .missing: return ""
    case .failed: return nil
    }
  }

  private func rebuildServices() {
    services = .live(rebrickableKey: rebrickableKey, bricksetKey: bricksetKey)
  }
}

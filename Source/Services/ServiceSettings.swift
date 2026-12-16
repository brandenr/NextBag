import Foundation
import Observation

/// The keys outside services need, and the services built from them. Lives
/// in the environment; changing a key rebuilds the services at once.
@MainActor
@Observable
final class ServiceSettings {
  static let rebrickableAccount = "rebrickable-api-key"

  private(set) var rebrickableKey: String
  private(set) var services: AppServices
  @ObservationIgnored private let keychain: KeychainStore

  init(keychain: KeychainStore = KeychainStore()) {
    self.keychain = keychain
    let key = keychain.string(for: Self.rebrickableAccount) ?? ""
    rebrickableKey = key
    services = .live(rebrickableKey: key)
  }

  var hasRebrickableKey: Bool { !rebrickableKey.isEmpty }

  /// Saves the key (or clears it when empty) and returns whether the
  /// Keychain took it. The services switch over even if it didn't, for now.
  @discardableResult
  func setRebrickableKey(_ key: String) -> Bool {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    let saved = keychain.set(trimmed, for: Self.rebrickableAccount)
    rebrickableKey = trimmed
    services = .live(rebrickableKey: trimmed)
    return saved
  }
}

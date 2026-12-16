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
  /// The key in use couldn't be saved to the Keychain, so the Keychain
  /// doesn't hold it and mustn't replace it.
  @ObservationIgnored private var keyIsOnlyInMemory = false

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
    // A key that couldn't be removed is still stored, so keep showing it.
    guard saved || !trimmed.isEmpty else { return false }
    keyIsOnlyInMemory = !saved
    rebrickableKey = trimmed
    services = .live(rebrickableKey: trimmed)
    return saved
  }

  /// Picks up a key saved or removed on another device, which arrives
  /// through iCloud Keychain while the app is running. Call when the app
  /// becomes active. A read the Keychain refuses (it can for a moment, as
  /// when the device is locked) changes nothing.
  func reloadFromKeychain() {
    guard !keyIsOnlyInMemory else { return }
    let stored: String
    switch keychain.read(Self.rebrickableAccount) {
    case .value(let value): stored = value
    case .missing: stored = ""
    case .failed: return
    }
    guard stored != rebrickableKey else { return }
    rebrickableKey = stored
    services = .live(rebrickableKey: stored)
  }
}

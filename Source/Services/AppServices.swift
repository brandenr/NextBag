import SwiftUI

/// Every outside service the app uses, handed to views through the environment.
/// A new integration adds a protocol in `ServiceProtocols.swift`, a property
/// here, a live implementation, and a fake in the tests.
nonisolated struct AppServices: Sendable {
  var catalog: any SetCatalog
  var instructions: any InstructionsProvider
  var partRecognizer: any PartRecognizer
  /// Plain downloads that need no key, such as set pictures and instruction
  /// PDFs. Tests and previews pass a fake.
  var http: any HTTPClient = AppServices.liveHTTP

  /// The app's one network session. Every live service is handed this, so
  /// nothing else reaches for `URLSession` itself.
  static let liveHTTP: any HTTPClient = URLSession.shared

  /// What ships until each live service is written: every call reports
  /// `ServiceError.notConfigured`, so views can show "coming soon" safely.
  /// Keyless downloads still work.
  static let unconfigured = AppServices(
    catalog: UnconfiguredService(),
    instructions: UnconfiguredService(),
    partRecognizer: UnconfiguredService()
  )

  /// The services the app runs with. Photo recognition (Brickognize) needs
  /// no key; the set catalog (Rebrickable) and instructions (Brickset) need
  /// the user's own API keys and stay unconfigured until one is entered in
  /// Settings.
  static func live(rebrickableKey: String, bricksetKey: String = "", http: any HTTPClient = AppServices.liveHTTP) -> AppServices {
    let rebrickable = rebrickableKey.trimmingCharacters(in: .whitespacesAndNewlines)
    let brickset = bricksetKey.trimmingCharacters(in: .whitespacesAndNewlines)
    let catalog: any SetCatalog = rebrickable.isEmpty ? UnconfiguredService() : RebrickableCatalog(apiKey: rebrickable, http: http)
    let instructions: any InstructionsProvider = brickset.isEmpty ? UnconfiguredService() : BricksetInstructions(apiKey: brickset, http: http)
    return AppServices(
      catalog: catalog,
      instructions: instructions,
      partRecognizer: BrickognizeRecognizer(http: http),
      http: http
    )
  }
}

extension EnvironmentValues {
  @Entry var services: AppServices = .unconfigured
}

/// Stands in for any service that isn't built yet.
nonisolated struct UnconfiguredService: SetCatalog, InstructionsProvider, PartRecognizer {
  func set(number: String) async throws -> CatalogSet {
    throw ServiceError.notConfigured(feature: "Set catalog")
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    throw ServiceError.notConfigured(feature: "Parts lists")
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    throw ServiceError.notConfigured(feature: "Part lookup")
  }

  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet] {
    throw ServiceError.notConfigured(feature: "Instructions")
  }

  func recognize(imageData: Data) async throws -> [RecognizedItem] {
    throw ServiceError.notConfigured(feature: "Photo part lookup")
  }
}

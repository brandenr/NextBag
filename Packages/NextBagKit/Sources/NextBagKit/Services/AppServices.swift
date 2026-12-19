import Foundation

/// Every outside service the app uses, handed to views through the environment.
/// A new integration adds a protocol in `ServiceProtocols.swift`, a property
/// here, a live implementation, and a fake in the tests.
public nonisolated struct AppServices: Sendable {
  public var catalog: any SetCatalog
  public var instructions: any InstructionsProvider
  public var partRecognizer: any PartRecognizer
  /// LEGO.com retail prices. Needs the Brickset key, like instructions.
  public var prices: any PriceProvider = UnconfiguredService()
  /// Plain downloads that need no key, such as set pictures and instruction
  /// PDFs. Tests and previews pass a fake.
  public var http: any HTTPClient = AppServices.liveHTTP
  /// Where to buy a set. Needs no key, so it's the same in every build.
  public var storeLinks: any StoreLinkProvider = StoreSearchLinks()

  /// The app's one network session. Every live service is handed this, so
  /// nothing else reaches for `URLSession` itself.
  public static let liveHTTP: any HTTPClient = URLSession.shared

  /// What ships until each live service is written: every call reports
  /// `ServiceError.notConfigured`, so views can show "coming soon" safely.
  /// Keyless downloads still work.
  public static let unconfigured = AppServices(
    catalog: UnconfiguredService(),
    instructions: UnconfiguredService(),
    partRecognizer: UnconfiguredService()
  )

  /// The services the app runs with. Photo recognition (Brickognize) needs
  /// no key; the set catalog (Rebrickable), instructions and prices (Brickset) need
  /// the user's own API keys and stay unconfigured until one is entered in
  /// Settings.
  public static func live(rebrickableKey: String, bricksetKey: String = "", http: any HTTPClient = AppServices.liveHTTP) -> AppServices {
    let rebrickable = rebrickableKey.trimmingCharacters(in: .whitespacesAndNewlines)
    let brickset = bricksetKey.trimmingCharacters(in: .whitespacesAndNewlines)
    let catalog: any SetCatalog = rebrickable.isEmpty
      ? UnconfiguredService()
      : CachedPartsCatalog(base: RebrickableCatalog(apiKey: rebrickable, http: http), cache: .shared)
    let instructions: any InstructionsProvider = brickset.isEmpty ? UnconfiguredService() : BricksetInstructions(apiKey: brickset, http: http)
    let prices: any PriceProvider = brickset.isEmpty ? UnconfiguredService() : BricksetRetailPrices(apiKey: brickset, http: http)
    return AppServices(
      catalog: catalog,
      instructions: instructions,
      partRecognizer: BrickognizeRecognizer(http: http),
      prices: prices,
      http: http
    )
  }
}

/// Stands in for any service that isn't built yet.
nonisolated struct UnconfiguredService: SetCatalog, InstructionsProvider, PartRecognizer, PriceProvider {
  func set(number: String) async throws -> CatalogSet {
    throw ServiceError.notConfigured(feature: "Set catalog")
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    throw ServiceError.notConfigured(feature: "Parts lists")
  }

  func minifigures(inSet setNumber: String) async throws -> [CatalogMinifigure] {
    throw ServiceError.notConfigured(feature: "Minifigures")
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    throw ServiceError.notConfigured(feature: "Part lookup")
  }

  func catalogPartNumber(for partNumber: String) async throws -> String {
    throw ServiceError.notConfigured(feature: "Part lookup")
  }

  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage {
    throw ServiceError.notConfigured(feature: "Set catalog")
  }

  func themes() async throws -> [CatalogTheme] {
    throw ServiceError.notConfigured(feature: "Set catalog")
  }

  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet] {
    throw ServiceError.notConfigured(feature: "Instructions")
  }

  func recognize(imageData: Data) async throws -> [RecognizedItem] {
    throw ServiceError.notConfigured(feature: "Photo part lookup")
  }

  func retailInfo(forSet setNumber: String, region: RetailRegion) async throws -> RetailInfo {
    throw ServiceError.notConfigured(feature: "Retail prices")
  }
}

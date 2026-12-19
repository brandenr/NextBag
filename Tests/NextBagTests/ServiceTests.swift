import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

/// A catalog with fixed answers, the pattern every service test follows.
private nonisolated struct FakeCatalog: PartialSetCatalog {
  /// Part numbers in each set's parts list.
  var partsBySet: [String: [String]] = [:]

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    (partsBySet[setNumber] ?? []).map { CatalogPart(partNumber: $0, name: $0, color: nil, quantity: 1, kind: .brick) }
  }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    []
  }
}

@Suite struct ServiceTests {
  @Test func unconfiguredServicesSayWhichFeatureIsMissing() async {
    let services = AppServices.unconfigured
    await #expect(throws: ServiceError.notConfigured(feature: "Parts lists")) {
      try await services.catalog.parts(inSet: "75316")
    }
    await #expect(throws: ServiceError.notConfigured(feature: "Photo part lookup")) {
      try await services.partRecognizer.recognize(imageData: Data())
    }
  }

  @Test func matcherReadsOnlyOwnedSets() async throws {
    let catalog = FakeCatalog(partsBySet: ["75316": ["3001"], "10230": ["3001", "3020"], "99999": ["3001"], "21129": ["3020"]])
    let matches = try await OwnedSetMatcher(catalog: catalog)
      .ownedSets(containingPart: "3001", ownedSetNumbers: ["75316", "10230", "21129"])
    #expect(matches.setNumbers == ["10230", "75316"])
  }

  @Test func liveServicesNeedAKeyOnlyForTheCatalog() async {
    let services = AppServices.live(rebrickableKey: "  ")
    await #expect(throws: ServiceError.notConfigured(feature: "Set catalog")) {
      try await services.catalog.set(number: "75316")
    }
    #expect(services.partRecognizer is BrickognizeRecognizer)
    // Parts lists are kept on the device, in front of Rebrickable.
    let catalog = AppServices.live(rebrickableKey: "abc").catalog as? CachedPartsCatalog
    #expect(catalog?.base is RebrickableCatalog)
  }

  @Test func liveServicesShareTheGivenNetworkClient() async throws {
    let http = FakeHTTPClient(["/predict": [.init(status: 200, body: "[]")]])
    let services = AppServices.live(rebrickableKey: "", http: http)
    #expect(services.http as? FakeHTTPClient === http)
    _ = try? await services.partRecognizer.recognize(imageData: Data())
    #expect(http.requests.map { $0.url?.host() } == ["api.brickognize.com"])
    // Without a fake, downloads use the app's one session.
    #expect(AppServices.unconfigured.http as? URLSession === URLSession.shared)
  }

  @Test(arguments: [("75316-1", "75316"), ("75316", "75316"), (" 6038-2 ", "6038"), ("Mixels", "mixels"), ("abc-x", "abc-x")])
  func setNumbersNormalize(raw: String, expected: String) {
    #expect(OwnedSetMatcher.normalized(raw) == expected)
  }
}

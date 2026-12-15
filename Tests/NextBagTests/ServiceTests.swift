import Foundation
import Testing
@testable import NextBag

/// A catalog with fixed answers, the pattern every service test follows.
private struct FakeCatalog: SetCatalog {
  var setsByPart: [String: [CatalogSet]] = [:]

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    setsByPart[partNumber] ?? []
  }
}

private func catalogSet(_ number: String) -> CatalogSet {
  CatalogSet(setNumber: number, name: "Set \(number)", theme: "Star Wars")
}

@Suite struct ServiceTests {
  @Test func unconfiguredServicesSayWhichFeatureIsMissing() async {
    let services = AppServices.unconfigured
    await #expect(throws: ServiceError.notConfigured(feature: "Parts lists")) {
      try await services.catalog.parts(inSet: "75316")
    }
    await #expect(throws: ServiceError.notConfigured(feature: "Photo part lookup")) {
      try await services.partRecognizer.recognizeParts(inImage: Data())
    }
  }

  @Test func matcherKeepsOnlyOwnedSets() async throws {
    let catalog = FakeCatalog(setsByPart: ["3001": [catalogSet("75316-1"), catalogSet("10230-1"), catalogSet("99999-1")]])
    let matches = try await OwnedSetMatcher(catalog: catalog)
      .ownedSets(containingPart: "3001", ownedSetNumbers: ["75316", "10230"])
    #expect(matches.map(\.setNumber) == ["75316-1", "10230-1"])
  }

  @Test(arguments: [("75316-1", "75316"), ("75316", "75316"), (" 6038-2 ", "6038"), ("Mixels", "mixels"), ("abc-x", "abc-x")])
  func setNumbersNormalize(raw: String, expected: String) {
    #expect(OwnedSetMatcher.normalized(raw) == expected)
  }
}

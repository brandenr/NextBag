import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

private func figure(_ number: String, _ quantity: Int = 1) -> CatalogMinifigure {
  CatalogMinifigure(figureNumber: number, name: "Figure \(number)", quantity: quantity)
}

struct MissingMinifiguresTests {
  @Test func countsRoundTripThroughTheStoredText() {
    var missing = MissingMinifigures()
    missing.setCount(2, for: "fig-000200")
    missing.setCount(1, for: " fig-000100 ")
    missing.setCount(0, for: "fig-000300")

    let stored = MissingMinifigures(encoded: missing.encoded)
    #expect(stored == missing)
    #expect(stored.count(for: "fig-000100") == 1)
    #expect(stored.count(for: "fig-000200") == 2)
    #expect(stored.count(for: "fig-000300") == 0)
    #expect(stored.totalFigures == 3)
    #expect(missing.encoded == "fig-000100\t\t1\nfig-000200\t\t2")
  }

  @Test func zeroRemovesAFigure() {
    var missing = MissingMinifigures()
    missing.setCount(1, for: "fig-1")
    missing.setCount(0, for: "fig-1")
    #expect(missing.isEmpty)
    #expect(missing.encoded.isEmpty)
  }

  @Test func mergingKeepsTheLargerCount() {
    var one = MissingMinifigures()
    one.setCount(1, for: "a")
    one.setCount(2, for: "b")
    var two = MissingMinifigures()
    two.setCount(3, for: "a")
    let merged = one.merged(with: two)
    #expect(merged.count(for: "a") == 3)
    #expect(merged.count(for: "b") == 2)
  }

  @Test func aSetSavesItsMissingFiguresAsText() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars")
    #expect(set.missingMinifigures.isEmpty)
    var missing = MissingMinifigures()
    missing.setCount(1, for: "fig-000123")
    set.missingMinifigures = missing
    #expect(set.missingMinifiguresRaw == "fig-000123\t\t1")
    #expect(set.missingMinifigures == missing)
  }
}

struct MinifigureRulesTests {
  @Test func countsFiguresAndCapsMarksAtWhatTheSetHas() {
    let figures = [figure("a", 2), figure("b")]
    var missing = MissingMinifigures()
    missing.setCount(5, for: "a")
    missing.setCount(1, for: "gone")
    #expect(MinifigureRules.totalFigures(in: figures) == 3)
    #expect(MinifigureRules.missingFigures(in: figures, missing: missing) == 2)
    #expect(MinifigureRules.clamped(-1, quantity: 2) == 0)
    #expect(MinifigureRules.clamped(3, quantity: 2) == 2)
  }

  @Test func summarySaysWhatsMissing() {
    #expect(MinifigureRules.summary(missingFigures: 0) == "Every minifigure is here")
    #expect(MinifigureRules.summary(missingFigures: 2).contains("2"))
  }
}

/// Answers each set's minifigures from a table.
private nonisolated struct FigureCatalog: PartialSetCatalog {
  var figuresBySet: [String: [CatalogMinifigure]] = [:]
  var failure: ServiceError?

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
  func minifigures(inSet setNumber: String) async throws -> [CatalogMinifigure] {
    if let failure { throw failure }
    guard let figures = figuresBySet[setNumber] else { throw ServiceError.notFound }
    return figures
  }
}

struct MinifigureLoadingTests {
  private func makeLoader() -> CatalogListLoader<CatalogMinifigure> {
    CatalogListLoader(wording: .minifigures)
  }

  @Test func loadsTheSetsFigures() async {
    let loader = makeLoader()
    let catalog = FigureCatalog(figuresBySet: ["75316": [figure("fig-1"), figure("fig-2")]])
    await loader.load(setNumber: "75316") { try await catalog.minifigures(inSet: $0) }
    #expect(loader.phase == .loaded)
    #expect(loader.items.map(\.figureNumber) == ["fig-1", "fig-2"])
    #expect(loader.isShowing(setNumber: "75316-1"))
  }

  @Test func aSetWithNoFiguresSaysSo() async {
    let loader = makeLoader()
    let catalog = FigureCatalog(figuresBySet: ["6000": []])
    await loader.load(setNumber: "6000") { try await catalog.minifigures(inSet: $0) }
    #expect(loader.phase == .failed)
    #expect(loader.message == CatalogListWording.minifigures.empty)
  }

  @Test func failuresUseTheMinifiguresWording() async {
    let loader = makeLoader()
    let missingKey = FigureCatalog(failure: .notConfigured(feature: "Minifigures"))
    await loader.load(setNumber: "75316") { try await missingKey.minifigures(inSet: $0) }
    #expect(loader.needsCatalogKey)
    #expect(loader.message == CatalogListWording.minifigures.needsKey)

    await loader.load(setNumber: "99999") { try await FigureCatalog().minifigures(inSet: $0) }
    #expect(!loader.needsCatalogKey)
    #expect(loader.message == CatalogListWording.minifigures.notFound)
  }

  @Test func theUnconfiguredCatalogAsksForAKey() async {
    await #expect(throws: ServiceError.notConfigured(feature: "Minifigures")) {
      try await AppServices.unconfigured.catalog.minifigures(inSet: "75316")
    }
  }

  @Test func rebrickableListsASetsFigures() async throws {
    let body = #"{"count": 2, "next": null, "results": [{"id": 1, "set_num": "fig-000123", "set_name": "Mandalorian", "quantity": 1, "set_img_url": "https://cdn.example.com/fig-000123.jpg"}, {"id": 2, "set_num": "fig-000456", "set_name": "Grogu", "quantity": 2, "set_img_url": null}]}"#
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/75316-1/minifigs?page_size=1000": [.init(status: 200, body: body)],
    ])
    let figures = try await RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero).minifigures(inSet: "75316")
    #expect(figures == [
      CatalogMinifigure(figureNumber: "fig-000123", name: "Mandalorian", quantity: 1, imageURL: URL(string: "https://cdn.example.com/fig-000123.jpg")),
      CatalogMinifigure(figureNumber: "fig-000456", name: "Grogu", quantity: 2),
    ])
  }
}

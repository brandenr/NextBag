import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

private nonisolated struct PieceCatalog: PartialSetCatalog {
  var setsByPart: [String: [CatalogSet]] = [:]
  var notConfigured = false
  /// Parts whose lookup fails as if Rebrickable stayed rate-limited.
  var failingParts: Set<String> = []

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    if notConfigured { throw ServiceError.notConfigured(feature: "Part lookup") }
    if failingParts.contains(partNumber) { throw ServiceError.rateLimited }
    guard let sets = setsByPart[partNumber] else { throw ServiceError.notFound }
    return sets
  }
}

private func catalogSet(_ number: String, _ name: String = "Set") -> CatalogSet {
  CatalogSet(setNumber: number, name: name, theme: "Star Wars")
}

private func guess(_ number: String) -> PieceGuess {
  PieceGuess(partNumber: number, name: "Part \(number)")
}

private func recognized(_ id: String, _ confidence: Double, kind: RecognizedItem.Kind = .part, name: String? = nil) -> RecognizedItem {
  RecognizedItem(kind: kind, itemID: id, name: name ?? "Part \(id)", confidence: confidence)
}

struct PieceFinderTests {
  @Test func onlyOwnedSetsAreFoundWhateverTheirSuffix() async throws {
    let catalog = PieceCatalog(setsByPart: [
      "3001": [catalogSet("75316-1"), catalogSet("10497-1"), catalogSet("6038-1")],
    ])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("3001")], ownedSetNumbers: ["75316", "6038-1", "21129"])

    #expect(result.matches.map(\.set.setNumber) == ["75316-1", "6038-1"])
    #expect(result.matches.map(\.id) == ["75316", "6038"])
    #expect(result.matches.allSatisfy({ $0.matchedPieces == ["Part 3001"] }))
    #expect(!result.needsCatalog)
  }

  @Test func setsWithTheLikeliestGuessComeFirstAndAppearOnce() async throws {
    let catalog = PieceCatalog(setsByPart: [
      "a": [catalogSet("1-1")],
      "b": [catalogSet("2-1"), catalogSet("1-1")],
    ])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("a"), guess("b")], ownedSetNumbers: ["1", "2"])

    #expect(result.matches.map(\.set.setNumber) == ["1-1", "2-1"])
    #expect(result.matches[0].matchedPieces == ["Part a", "Part b"])
    #expect(result.matches[1].matchedPieces == ["Part b"])
  }

  @Test func looksUpOnlyAFewGuesses() async throws {
    let catalog = PieceCatalog(setsByPart: [
      "a": [catalogSet("1-1")], "b": [catalogSet("2-1")],
      "c": [catalogSet("3-1")], "d": [catalogSet("4-1")],
    ])
    let result = try await PieceFinder(catalog: catalog, maximumPieces: 2)
      .ownedSets(for: ["a", "b", "c", "d"].map(guess), ownedSetNumbers: ["1", "2", "3", "4"])
    #expect(result.searched.map(\.partNumber) == ["a", "b"])
    #expect(result.matches.map(\.set.setNumber) == ["1-1", "2-1"])
  }

  @Test func anUnknownPartIsReportedNotThrown() async throws {
    let result = try await PieceFinder(catalog: PieceCatalog())
      .ownedSets(for: [guess("nope")], ownedSetNumbers: ["1"])
    #expect(result.matches.isEmpty)
    #expect(result.unknownPieces == [guess("nope")])
    #expect(PieceFinderModel.noMatchMessage(result, typed: true).contains("doesn't know part nope"))
  }

  @Test func aMissingKeyIsReportedNotThrown() async throws {
    let result = try await PieceFinder(catalog: PieceCatalog(notConfigured: true))
      .ownedSets(for: [guess("a"), guess("b")], ownedSetNumbers: ["1"])
    #expect(result.needsCatalog)
    #expect(result.matches.isEmpty)
  }

  @Test func oneFailedGuessKeepsTheOthers() async throws {
    let catalog = PieceCatalog(setsByPart: ["a": [catalogSet("1-1")]], failingParts: ["b"])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("b"), guess("a")], ownedSetNumbers: ["1"])
    #expect(result.matches.map(\.set.setNumber) == ["1-1"])
  }

  @Test func failuresWithNothingAnsweredAreThrown() async {
    let catalog = PieceCatalog(failingParts: ["a"])
    await #expect(throws: ServiceError.rateLimited) {
      try await PieceFinder(catalog: catalog).ownedSets(for: [guess("a")], ownedSetNumbers: ["1"])
    }
  }

  @Test func noOwnedSetsMeansNoLookups() async throws {
    // Every lookup would fail, so a lookup made would throw.
    let catalog = PieceCatalog(failingParts: ["a"])
    let result = try await PieceFinder(catalog: catalog).ownedSets(for: [guess("a")], ownedSetNumbers: [])
    #expect(result.matches.isEmpty)
  }

  @Test func guessesAreSurePartsLikeliestFirstEachOnce() {
    let items = [
      recognized("6038-1", 0.95, kind: .set),
      recognized("3001", 0.4),
      recognized("3069bpr0099", 0.9, name: "Tile 1 x 2 with print"),
      recognized("3001", 0.35),
      recognized("3010", 0.1),
      recognized("3622", 0.3, name: ""),
      recognized("3004", 0.28),
    ]
    let guesses = PieceFinder.guesses(from: items, minimumConfidence: 0.25, limit: 3)
    #expect(guesses == [
      PieceGuess(partNumber: "3069bpr0099", name: "Tile 1 x 2 with print"),
      PieceGuess(partNumber: "3001", name: "Part 3001"),
      PieceGuess(partNumber: "3622", name: "Part 3622"),
    ])
  }

  @Test func typedPartNumbersAreCleaned() {
    #expect(PieceFinder.cleanedPartNumber(" 3001 ") == "3001")
    #expect(PieceFinder.cleanedPartNumber("#3069bpr0099") == "3069bpr0099")
    #expect(PieceFinder.cleanedPartNumber("# 3001") == "3001")
    #expect(PieceFinder.cleanedPartNumber("") == nil)
    #expect(PieceFinder.cleanedPartNumber("30 01") == nil)
    #expect(PieceFinder.cleanedPartNumber("3001/2") == nil)
    #expect(PieceFinder.typedGuess("3001") == PieceGuess(partNumber: "3001", name: "Part 3001"))
  }

  @Test func aMatchStandsForEveryOwnedCopy() {
    let match = OwnedPieceMatch(set: catalogSet("75316-1"), matchedPieces: [])
    let owned = ["75316", "75316-1", "10497", " 75316 "]
    #expect(PieceFinder.owned(owned, matching: match, setNumber: { $0 }) == ["75316", "75316-1", " 75316 "])
  }
}

// MARK: - The screen's model

private nonisolated struct NothingRecognizer: PartRecognizer {
  func recognize(imageData: Data) async throws -> [RecognizedItem] { [] }
}

private func services(_ catalog: some SetCatalog) -> AppServices {
  AppServices(catalog: catalog, instructions: UnconfiguredService(), partRecognizer: NothingRecognizer())
}

struct PieceFinderModelTests {
  @Test func aTypedNumberFindsOwnedSets() async {
    let model = PieceFinderModel()
    let catalog = PieceCatalog(setsByPart: ["3001": [catalogSet("75316-1", "Mandalorian Starfighter")]])
    await model.search(partNumber: "3001", services: services(catalog), ownedSetNumbers: ["75316"])

    #expect(model.phase == .finished)
    #expect(model.matches.map(\.set.name) == ["Mandalorian Starfighter"])
    #expect(model.message == nil)
  }

  @Test func noOwnedSetSaysSo() async {
    let model = PieceFinderModel()
    let catalog = PieceCatalog(setsByPart: ["3001": [catalogSet("10497-1")]])
    await model.search(partNumber: "3001", services: services(catalog), ownedSetNumbers: ["75316"])

    #expect(model.matches.isEmpty)
    #expect(model.message?.contains("None of your sets") == true)
  }

  @Test func aMissingKeyAsksForOne() async {
    let model = PieceFinderModel()
    await model.search(partNumber: "3001", services: .unconfigured, ownedSetNumbers: ["75316"])
    #expect(model.phase == .finished)
    #expect(model.needsCatalogKey)
    #expect(model.message != nil)
  }

  @Test func anEmptyCollectionIsExplained() async {
    let model = PieceFinderModel()
    await model.search(partNumber: "3001", services: services(PieceCatalog()), ownedSetNumbers: [])
    #expect(model.message == PieceFinderModel.noOwnedSetsMessage)
  }

  @Test func aBadNumberIsExplained() async {
    let model = PieceFinderModel()
    await model.search(partNumber: "not a number", services: services(PieceCatalog()), ownedSetNumbers: ["1"])
    #expect(model.phase == .finished)
    #expect(model.message?.hasPrefix("Type a part number") == true)
  }

  @Test func resetClearsResults() async {
    let model = PieceFinderModel()
    let catalog = PieceCatalog(setsByPart: ["3001": [catalogSet("1-1")]])
    await model.search(partNumber: "3001", services: services(catalog), ownedSetNumbers: ["1"])
    model.reset()
    #expect(model.phase == .idle)
    #expect(model.matches.isEmpty)
  }
}

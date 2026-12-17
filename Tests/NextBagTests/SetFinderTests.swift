import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

private nonisolated struct FakeCatalog: PartialSetCatalog {
  var sets: [String: CatalogSet] = [:]
  var setsByPart: [String: [CatalogSet]] = [:]
  var notConfigured = false
  /// Parts whose lookup fails as if Rebrickable stayed rate-limited.
  var failingParts: Set<String> = []

  func set(number: String) async throws -> CatalogSet {
    if notConfigured { throw ServiceError.notConfigured(feature: "Set catalog") }
    guard let set = sets[number] else { throw ServiceError.notFound }
    return set
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    if notConfigured { throw ServiceError.notConfigured(feature: "Set catalog") }
    if failingParts.contains(partNumber) { throw ServiceError.rateLimited }
    guard let sets = setsByPart[partNumber] else { throw ServiceError.notFound }
    return sets
  }
}

private func catalogSet(_ number: String, _ name: String) -> CatalogSet {
  CatalogSet(setNumber: number, name: name, theme: "Star Wars")
}

private func part(_ id: String, _ confidence: Double) -> RecognizedItem {
  RecognizedItem(kind: .part, itemID: id, name: "Part \(id)", confidence: confidence)
}

struct SetFinderTests {
  @Test func aSetWithTheLikeliestGuessComesFirst() async throws {
    let catalog = FakeCatalog(setsByPart: [
      "a": [catalogSet("1-1", "One"), catalogSet("2-1", "Two")],
      "b": [catalogSet("2-1", "Two")],
    ])
    let result = try await SetFinder(catalog: catalog)
      .candidates(for: [part("a", 0.8), part("b", 0.7)], ownedSetNumbers: ["1"])

    #expect(result.candidates.map(\.set.setNumber) == ["2-1", "1-1"])
    #expect(result.candidates[0].matchedPieces == ["Part a", "Part b"])
    #expect(result.candidates[1].isOwned)
    #expect(!result.candidates[0].isOwned)
  }

  @Test func guessesForOnePieceDoNotAddUp() async throws {
    // "b" and "c" are two weaker guesses for the same piece; together they
    // must not outrank the set holding the strong guess "a".
    let catalog = FakeCatalog(setsByPart: [
      "a": [catalogSet("1-1", "One")],
      "b": [catalogSet("2-1", "Two")],
      "c": [catalogSet("2-1", "Two")],
    ])
    let result = try await SetFinder(catalog: catalog)
      .candidates(for: [part("a", 0.9), part("b", 0.6), part("c", 0.6)], ownedSetNumbers: [])

    #expect(result.candidates.map(\.set.setNumber) == ["1-1", "2-1"])
    #expect(result.candidates[1].matchedPieces == ["Part b", "Part c"])
  }

  @Test func aSetNamedOutrightLeads() async throws {
    let catalog = FakeCatalog(
      sets: ["75316-1": catalogSet("75316-1", "Mandalorian Starfighter")],
      setsByPart: ["a": [catalogSet("1-1", "One")]]
    )
    let named = RecognizedItem(kind: .set, itemID: "75316-1", name: "Mandalorian Starfighter", confidence: 0.4)
    let result = try await SetFinder(catalog: catalog).candidates(for: [part("a", 0.99), named], ownedSetNumbers: [])

    #expect(result.candidates.first?.set.setNumber == "75316-1")
    #expect(result.candidates.first?.matchedWholeSet == true)
  }

  @Test func aNamedSetTheCatalogLacksIsStillOffered() async throws {
    let named = RecognizedItem(kind: .set, itemID: "6038-1", name: "Wolfpack Renegades", confidence: 0.9)
    let result = try await SetFinder(catalog: FakeCatalog()).candidates(for: [named], ownedSetNumbers: [])
    #expect(result.candidates.map(\.set.name) == ["Wolfpack Renegades"])
  }

  @Test func skipsUnsurePiecesAndLooksUpOnlyAFew() async throws {
    let catalog = FakeCatalog(setsByPart: [
      "a": [catalogSet("1-1", "One")], "b": [catalogSet("2-1", "Two")],
      "c": [catalogSet("3-1", "Three")], "d": [catalogSet("4-1", "Four")],
      "e": [catalogSet("5-1", "Five")],
    ])
    let pieces = [part("a", 0.9), part("b", 0.8), part("c", 0.1), part("d", 0.7), part("e", 0.6)]
    let result = try await SetFinder(catalog: catalog).candidates(for: pieces, ownedSetNumbers: [])
    #expect(Set(result.candidates.map(\.set.setNumber)) == ["1-1", "2-1", "4-1"])
  }

  @Test func aMissingCatalogKeyStillOffersNamedSets() async throws {
    let named = RecognizedItem(kind: .set, itemID: "6038-1", name: "Wolfpack Renegades", confidence: 0.9)
    let result = try await SetFinder(catalog: FakeCatalog(notConfigured: true))
      .candidates(for: [part("a", 0.9), named], ownedSetNumbers: [])
    #expect(result.needsCatalog)
    #expect(result.candidates.map(\.set.name) == ["Wolfpack Renegades"])
  }

  @Test func oneFailedPieceKeepsTheOthers() async throws {
    let catalog = FakeCatalog(setsByPart: ["a": [catalogSet("1-1", "One")]], failingParts: ["b"])
    let result = try await SetFinder(catalog: catalog)
      .candidates(for: [part("b", 0.9), part("a", 0.8)], ownedSetNumbers: [])
    #expect(result.candidates.map(\.set.setNumber) == ["1-1"])
  }

  @Test func failuresWithNothingFoundAreThrown() async {
    let catalog = FakeCatalog(failingParts: ["a"])
    await #expect(throws: ServiceError.rateLimited) {
      try await SetFinder(catalog: catalog).candidates(for: [part("a", 0.9)], ownedSetNumbers: [])
    }
  }

  @Test func rarePiecesCountForMore() {
    #expect(SetFinder.specificity(setCount: 1) == 1)
    #expect(SetFinder.specificity(setCount: 1000) < SetFinder.specificity(setCount: 10))
    #expect(SetFinder.specificity(setCount: 0) == 0)

    let rare = part("rare", 0.6)
    let common = part("common", 0.9)
    let ranked = SetFinder.rank(
      namedSets: [],
      setsByPiece: [
        (rare, [catalogSet("1-1", "Rare home")]),
        (common, (0..<200).map { catalogSet("\($0 + 100)-1", "Common \($0)") }),
      ],
      ownedSetNumbers: [],
      limit: 5
    )
    #expect(ranked.first?.set.setNumber == "1-1")
    #expect(ranked.count == 5)
  }

  @Test func anOwnedSetWinsANearTie() {
    let piece = part("a", 0.8)
    let ranked = SetFinder.rank(
      namedSets: [],
      setsByPiece: [(piece, [catalogSet("1-1", "Alpha"), catalogSet("2-1", "Beta")])],
      ownedSetNumbers: ["2"],
      limit: 5
    )
    #expect(ranked.map(\.set.setNumber) == ["2-1", "1-1"])
    #expect(ranked.first?.isOwned == true)
  }

  @Test func aClearlyBetterMatchStillBeatsAnOwnedSet() {
    let ranked = SetFinder.rank(
      namedSets: [],
      setsByPiece: [
        (part("strong", 0.9), [catalogSet("1-1", "Not owned")]),
        (part("weak", 0.4), [catalogSet("2-1", "Owned")]),
      ],
      ownedSetNumbers: ["2-1"],
      limit: 5
    )
    #expect(ranked.map(\.set.setNumber) == ["1-1", "2-1"])
  }

  @Test func anOwnedPieceMatchNeverBeatsANamedSet() {
    let named = RecognizedItem(kind: .set, itemID: "3-1", name: "Named", confidence: 0.1)
    let ranked = SetFinder.rank(
      namedSets: [(named, catalogSet("3-1", "Named"))],
      setsByPiece: [(part("a", 1), [catalogSet("2-1", "Owned")])],
      ownedSetNumbers: ["2"],
      limit: 5
    )
    #expect(ranked.first?.set.setNumber == "3-1")
  }
}

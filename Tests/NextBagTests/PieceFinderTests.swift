import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

/// A catalog whose sets have fixed parts lists. Parts named in any list are
/// known; `catalogNumbers` renames a part the way Rebrickable renames a
/// BrickLink number.
private nonisolated struct PieceCatalog: PartialSetCatalog {
  /// Part numbers in each set, by the set number asked for.
  var partsBySet: [String: [String]] = [:]
  var catalogNumbers: [String: String] = [:]
  var notConfigured = false
  /// Parts whose lookup fails as if Rebrickable stayed rate-limited.
  var failingParts: Set<String> = []
  /// Sets whose parts list fails as if Rebrickable stayed rate-limited.
  var failingSets: Set<String> = []
  /// The catalog's own (bounded) list of sets with a part, used as a fallback.
  var setsByPart: [String: [CatalogSet]] = [:]
  var fallbackFails = false
  var log: RequestLog?

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    log?.record("parts \(setNumber)")
    if notConfigured { throw ServiceError.notConfigured(feature: "Parts lists") }
    if failingSets.contains(setNumber) { throw ServiceError.rateLimited }
    guard let numbers = partsBySet[setNumber] else { throw ServiceError.notFound }
    return numbers.map { CatalogPart(partNumber: $0, name: "Part \($0)", color: "Red", quantity: 1, kind: .brick) }
  }

  func catalogPartNumber(for partNumber: String) async throws -> String {
    if notConfigured { throw ServiceError.notConfigured(feature: "Part lookup") }
    if failingParts.contains(partNumber) { throw ServiceError.rateLimited }
    let number = catalogNumbers[partNumber] ?? partNumber
    let known = partsBySet.values.joined().contains { $0.caseInsensitiveCompare(number) == .orderedSame }
      || setsByPart[partNumber] != nil
    guard known else { throw ServiceError.notFound }
    return number
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    log?.record("sets with \(partNumber)")
    if fallbackFails || failingParts.contains(partNumber) { throw ServiceError.rateLimited }
    return setsByPart[partNumber] ?? []
  }
}

/// Answers one set's parts list with a response that can't be read, as a
/// broken inventory would, and passes everything else on.
private nonisolated struct BrokenSetCatalog: PartialSetCatalog {
  var base: PieceCatalog
  var broken: String

  func set(number: String) async throws -> CatalogSet { try await base.set(number: number) }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    if setNumber == broken { throw ServiceError.unreadableResponse }
    return try await base.parts(inSet: setNumber)
  }
  func catalogPartNumber(for partNumber: String) async throws -> String { try await base.catalogPartNumber(for: partNumber) }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { try await base.sets(containingPart: partNumber) }
}

/// Records what a fake was asked, in order.
private final nonisolated class RequestLog: @unchecked Sendable {
  private let lock = NSLock()
  private var entries: [String] = []
  func record(_ entry: String) { lock.withLock { entries.append(entry) } }
  var all: [String] { lock.withLock { entries } }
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
  @Test func everyOwnedSetWithThePartIsFoundAsTheOwnerWritesIt() async throws {
    let catalog = PieceCatalog(partsBySet: [
      "75316": ["3001", "3020"], "6038-1": ["3001"], "21129": ["3020"], "10497": ["3001"],
    ])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("3001")], ownedSetNumbers: ["75316", "6038-1", "21129"])

    #expect(result.matches.map(\.setNumber) == ["6038-1", "75316"])
    #expect(result.matches.map(\.id) == ["6038", "75316"])
    #expect(result.matches.allSatisfy({ $0.matchedPieces == ["Part 3001"] }))
    #expect(!result.needsCatalog)
  }

  @Test func setsWithTheLikeliestGuessComeFirstAndAppearOnce() async throws {
    let catalog = PieceCatalog(partsBySet: ["1": ["a", "b"], "2": ["b"]])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("b"), guess("a")], ownedSetNumbers: ["2", "1"])

    #expect(result.matches.map(\.setNumber) == ["1", "2"])
    #expect(result.matches[0].matchedPieces == ["Part b", "Part a"])
    #expect(result.matches[1].matchedPieces == ["Part b"])
  }

  @Test func looksUpOnlyAFewGuesses() async throws {
    let catalog = PieceCatalog(partsBySet: ["1": ["a"], "2": ["b"], "3": ["c"], "4": ["d"]])
    let result = try await PieceFinder(catalog: catalog, maximumPieces: 2)
      .ownedSets(for: ["a", "b", "c", "d"].map(guess), ownedSetNumbers: ["1", "2", "3", "4"])
    #expect(result.searched.map(\.partNumber) == ["a", "b"])
    #expect(result.matches.map(\.setNumber) == ["1", "2"])
  }

  @Test func anUnknownPartIsReportedNotThrown() async throws {
    let result = try await PieceFinder(catalog: PieceCatalog(partsBySet: ["1": ["3001"]]))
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
    let catalog = PieceCatalog(partsBySet: ["1": ["a"]], failingParts: ["b"])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("b"), guess("a")], ownedSetNumbers: ["1"])
    #expect(result.matches.map(\.setNumber) == ["1"])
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

  @Test func aSearchCutShortIsNotANo() async throws {
    let catalog = PieceCatalog(partsBySet: ["1": ["a"], "2": ["b"]], failingParts: ["b"])
    let result = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("a"), guess("b")], ownedSetNumbers: ["2"])
    #expect(result.matches.isEmpty)
    #expect(result.isIncomplete)
    #expect(PieceFinderModel.noMatchMessage(result, typed: false).contains("isn't a final answer"))
  }

  @Test func progressCountsEachOwnedSet() async throws {
    let catalog = PieceCatalog(partsBySet: ["1": ["a"], "2": [], "3": ["a"]])
    let seen = RequestLog()
    _ = try await PieceFinder(catalog: catalog)
      .ownedSets(for: [guess("a")], ownedSetNumbers: ["1", "2", "3"]) { checked, total in
        seen.record("\(checked)/\(total)")
      }
    #expect(seen.all == ["1/3", "2/3", "3/3"])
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
    let match = OwnedPieceMatch(setNumber: "75316-1", matchedPieces: [])
    let owned = ["75316", "75316-1", "10497", " 75316 "]
    #expect(PieceFinder.owned(owned, matching: match, setNumber: { $0 }) == ["75316", "75316-1", " 75316 "])
  }
}

// MARK: - Reading owned sets' parts lists

struct OwnedSetMatcherTests {
  @Test func theCatalogsNumberForThePartIsMatchedWhateverItsCase() async throws {
    let catalog = PieceCatalog(partsBySet: ["1": ["3069BPR0099"], "2": ["3069b"]], catalogNumbers: ["bl-3069": "3069bpr0099"])
    let found = try await OwnedSetMatcher(catalog: catalog)
      .ownedSets(containingPart: "bl-3069", ownedSetNumbers: ["1", "2"])
    #expect(found == OwnedSetMatcher.Matches(setNumbers: ["1"]))
  }

  @Test func eachSetIsReadOnceAndSetsWithoutAListAreSkipped() async throws {
    let log = RequestLog()
    let catalog = PieceCatalog(partsBySet: ["75316": ["a"]], setsByPart: ["a": [catalogSet("75316-1")]], log: log)
    let found = try await OwnedSetMatcher(catalog: catalog)
      .ownedSets(containingPart: "a", ownedSetNumbers: ["75316", "75316-1", "Mixels", " "])
    #expect(found.setNumbers == ["75316"])
    // A set with no parts list can't be in the catalog's list either, so there's no fallback.
    #expect(log.all == ["parts 75316", "parts Mixels"])
  }

  @Test func whenTheCatalogStopsAnsweringTheRestFallBackToItsList() async throws {
    let log = RequestLog()
    let catalog = PieceCatalog(
      partsBySet: ["1": ["a"], "2": ["a"], "3": ["x"]],
      failingSets: ["2"],
      setsByPart: ["a": [catalogSet("3-1"), catalogSet("1-1"), catalogSet("9-1")]],
      log: log
    )
    let found = try await OwnedSetMatcher(catalog: catalog)
      .ownedSets(containingPart: "a", ownedSetNumbers: ["1", "2", "3"])
    // Sets left only got the catalog's commonest-colors check, so they stay counted.
    #expect(found == OwnedSetMatcher.Matches(setNumbers: ["1", "3"], uncheckedCount: 2))
    #expect(log.all == ["parts 1", "parts 2", "sets with a"])
  }

  @Test func aSetThatFailsAloneDoesntStopTheOthers() async throws {
    let log = RequestLog()
    let catalog = PieceCatalog(partsBySet: ["1": ["a"], "3": ["a"]], log: log)
    let broken = BrokenSetCatalog(base: catalog, broken: "2")
    let found = try await OwnedSetMatcher(catalog: broken)
      .ownedSets(containingPart: "a", ownedSetNumbers: ["1", "2", "3"])
    #expect(found == OwnedSetMatcher.Matches(setNumbers: ["1", "3"], uncheckedCount: 1))
    #expect(log.all == ["parts 1", "parts 3", "sets with a"])
  }

  @Test func aFailedFallbackKeepsWhatWasReadAndCountsTheRest() async throws {
    let catalog = PieceCatalog(partsBySet: ["1": ["a"], "2": ["a"], "3": ["a"]], failingSets: ["2"], fallbackFails: true)
    let found = try await OwnedSetMatcher(catalog: catalog)
      .ownedSets(containingPart: "a", ownedSetNumbers: ["1", "2", "3"])
    #expect(found == OwnedSetMatcher.Matches(setNumbers: ["1"], uncheckedCount: 2))
  }

  @Test func aSearchCutShortWithNothingFoundThrows() async {
    // Set 1 was read and lacks the part, but set 2 was never checked.
    let catalog = PieceCatalog(partsBySet: ["1": ["x"], "2": ["a"]], failingSets: ["2"], fallbackFails: true)
    await #expect(throws: ServiceError.rateLimited) {
      try await OwnedSetMatcher(catalog: catalog).ownedSets(containingPart: "a", ownedSetNumbers: ["1", "2"])
    }
  }

  @Test func nothingReadAndAFailedFallbackThrows() async {
    let catalog = PieceCatalog(partsBySet: ["1": ["a"]], failingSets: ["1"], fallbackFails: true)
    await #expect(throws: ServiceError.rateLimited) {
      try await OwnedSetMatcher(catalog: catalog).ownedSets(containingPart: "a", ownedSetNumbers: ["1"])
    }
  }

  @Test func ownedNumbersAreReadInNumberOrder() {
    #expect(OwnedSetMatcher.oneNumberPerSet(["10497", "6038-1", "6038", "75316", ""]).first == "6038")
    #expect(OwnedSetMatcher.oneNumberPerSet(["10497", "6038-1", "75316", "", "  "]) == ["6038-1", "10497", "75316"])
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
    let catalog = PieceCatalog(partsBySet: ["75316": ["3001"]])
    await model.search(partNumber: "3001", services: services(catalog), ownedSetNumbers: ["75316"])

    #expect(model.phase == .finished)
    #expect(model.matches.map(\.setNumber) == ["75316"])
    #expect(model.message == nil)
    #expect(model.setsChecked == 1 && model.setsToCheck == 1)
  }

  @Test func noOwnedSetSaysSo() async {
    let model = PieceFinderModel()
    let catalog = PieceCatalog(partsBySet: ["75316": ["3020"], "10497": ["3001"]])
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
    let catalog = PieceCatalog(partsBySet: ["1": ["3001"]])
    await model.search(partNumber: "3001", services: services(catalog), ownedSetNumbers: ["1"])
    model.reset()
    #expect(model.phase == .idle)
    #expect(model.matches.isEmpty)
    #expect(model.setsToCheck == 0)
  }
}

import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

private func part(
  _ number: String,
  _ name: String,
  color: String? = "Red",
  quantity: Int = 1,
  kind: CatalogPart.Kind = .brick
) -> CatalogPart {
  CatalogPart(partNumber: number, name: name, color: color, quantity: quantity, kind: kind, imageURL: nil)
}

private func key(_ number: String, _ color: String? = "Red") -> MissingParts.Key {
  MissingParts.Key(partNumber: number, color: color)
}

struct PartsListRulesTests {
  @Test func groupsComeAsPartsThenStickersThenPrinted() {
    let parts = [
      part("973pr1", "Torso Print", kind: .printed),
      part("sticker1", "Sticker Sheet", color: "White", kind: .sticker),
      part("3001", "Brick 2 x 4"),
      part("3626", "Minifig Head", color: "Yellow", kind: .minifigure),
      part("x1", "Odd piece", kind: .other),
    ]
    let groups = PartsListRules.groups(for: parts, missing: MissingParts(), missingOnly: false)

    #expect(groups.map(\.kind) == [.regular, .stickers, .printed])
    #expect(Set(groups[0].lines.map(\.part.partNumber)) == ["3001", "3626", "x1"])
    #expect(groups[1].lines.map(\.part.partNumber) == ["sticker1"])
    #expect(groups[2].lines.map(\.part.partNumber) == ["973pr1"])
  }

  @Test func emptyGroupsAreLeftOut() {
    let groups = PartsListRules.groups(for: [part("3001", "Brick 2 x 4")], missing: MissingParts(), missingOnly: false)
    #expect(groups.map(\.kind) == [.regular])
    #expect(PartsListRules.groups(for: [], missing: MissingParts(), missingOnly: false).isEmpty)
  }

  @Test func linesSortByColorThenNameWithNoColorLast() {
    let parts = [
      part("3003", "Brick 2 x 2", color: "Red"),
      part("3001", "Brick 2 x 4", color: "Blue"),
      part("9999", "Mystery", color: nil),
      part("3002", "Brick 2 x 3", color: "Red"),
    ]
    let lines = PartsListRules.groups(for: parts, missing: MissingParts(), missingOnly: false)[0].lines
    #expect(lines.map(\.part.partNumber) == ["3001", "3003", "3002", "9999"])
  }

  @Test func theSamePartAndColorIsOneLine() {
    let parts = [
      part("3001", "Brick 2 x 4", color: "Red", quantity: 2),
      part("3001", "Brick 2 x 4", color: "Blue", quantity: 1),
      part("3001", "Brick 2 x 4", color: "Red", quantity: 3),
    ]
    let merged = PartsListRules.merged(parts)
    #expect(merged.count == 2)
    #expect(merged.first(where: { $0.color == "Red" })?.quantity == 5)
    #expect(PartsListRules.quantities(parts)[key("3001", "Red")] == 5)
    #expect(PartsListRules.groups(for: parts, missing: MissingParts(), missingOnly: false)[0].pieceCount == 6)
  }

  @Test func missingOnlyKeepsMarkedLines() {
    let parts = [
      part("3001", "Brick 2 x 4", quantity: 4),
      part("3002", "Brick 2 x 3", quantity: 2),
      part("st1", "Sticker", color: "White", kind: .sticker),
    ]
    var missing = MissingParts()
    missing.setCount(1, for: key("3002"))

    let groups = PartsListRules.groups(for: parts, missing: missing, missingOnly: true)
    #expect(groups.map(\.kind) == [.regular])
    #expect(groups[0].lines.map(\.part.partNumber) == ["3002"])

    let none = PartsListRules.groups(for: parts, missing: MissingParts(), missingOnly: true)
    #expect(none.isEmpty)
  }

  @Test func aLineKeyMatchesHowMissingPartsStoresIt() {
    // Missing counts are written with the line's key, so it must survive
    // a trip through the stored text.
    let line = PartsListLine(part: part("3001", "Brick 2 x 4", color: "Light Bluish Gray"))
    var missing = MissingParts()
    missing.setCount(2, for: line.key)
    let reloaded = MissingParts(encoded: missing.encoded)
    #expect(reloaded.count(for: line.key) == 2)

    let noColor = PartsListLine(part: part("3001", "Brick 2 x 4", color: nil))
    missing.setCount(1, for: noColor.key)
    #expect(MissingParts(encoded: missing.encoded).count(for: noColor.key) == 1)
  }

  @Test func missingCountsStayWithinTheSetsQuantity() {
    #expect(PartsListRules.clamped(-1, quantity: 4) == 0)
    #expect(PartsListRules.clamped(3, quantity: 4) == 3)
    #expect(PartsListRules.clamped(9, quantity: 4) == 4)
    #expect(PartsListRules.clamped(1, quantity: 0) == 0)
  }

  @Test func missingPiecesCountOnlyListedPartsUpToTheirQuantity() {
    let parts = [part("3001", "Brick 2 x 4", quantity: 4), part("3002", "Brick 2 x 3", quantity: 2)]
    var missing = MissingParts()
    missing.setCount(10, for: key("3001"))
    missing.setCount(1, for: key("3002"))
    missing.setCount(5, for: key("9999"))
    #expect(PartsListRules.missingPieces(in: parts, missing: missing) == 5)
  }

  @Test func summaryReadsNaturally() {
    #expect(PartsListRules.summary(missingPieces: 0) == "No pieces missing")
    #expect(PartsListRules.summary(missingPieces: 1) == "1 piece missing")
    #expect(PartsListRules.summary(missingPieces: 3) == "3 pieces missing")
  }

  @Test func colorHexBecomesRGB() {
    #expect(PartsListRules.rgb(fromHex: "C91A09") == 0xC91A09)
    #expect(PartsListRules.rgb(fromHex: "#05131D") == 0x05131D)
    #expect(PartsListRules.rgb(fromHex: "nope") == nil)
    #expect(PartsListRules.rgb(fromHex: nil) == nil)
  }

  @Test func groupKindsFollowCatalogKinds() {
    #expect(PartsListGroupKind(.brick) == .regular)
    #expect(PartsListGroupKind(.minifigure) == .regular)
    #expect(PartsListGroupKind(.other) == .regular)
    #expect(PartsListGroupKind(.sticker) == .stickers)
    #expect(PartsListGroupKind(.printed) == .printed)
  }
}

// MARK: - Loading

private nonisolated struct PartsCatalog: PartialSetCatalog {
  var partsBySet: [String: [CatalogPart]] = [:]
  var failure: ServiceError?

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    if let failure { throw failure }
    guard let parts = partsBySet[setNumber] else { throw ServiceError.notFound }
    return parts
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

struct SetPartsLoaderTests {
  @Test func loadsTheSetsParts() async {
    let catalog = PartsCatalog(partsBySet: ["75316": [part("3001", "Brick 2 x 4")]])
    let loader = SetPartsLoader()
    await loader.load(setNumber: "75316", catalog: catalog)

    #expect(loader.phase == .loaded)
    #expect(loader.parts.map(\.partNumber) == ["3001"])
    #expect(loader.message == nil)
    #expect(loader.isShowing(setNumber: "75316"))
    #expect(loader.isShowing(setNumber: "75316-1"))
    #expect(!loader.isShowing(setNumber: "10497"))
  }

  @Test func aMissingKeyAsksForOne() async {
    let loader = SetPartsLoader()
    await loader.load(setNumber: "75316", catalog: PartsCatalog(failure: .notConfigured(feature: "Parts lists")))

    #expect(loader.phase == .failed)
    #expect(loader.needsCatalogKey)
    #expect(loader.message?.contains("Rebrickable key") == true)
  }

  @Test func theUnconfiguredCatalogFailsPlainly() async {
    let loader = SetPartsLoader()
    await loader.load(setNumber: "75316", catalog: UnconfiguredService())
    #expect(loader.phase == .failed)
    #expect(loader.needsCatalogKey)
  }

  @Test func anUnknownSetSaysSo() async {
    let loader = SetPartsLoader()
    await loader.load(setNumber: "99999", catalog: PartsCatalog())
    #expect(loader.phase == .failed)
    #expect(!loader.needsCatalogKey)
    #expect(loader.message == SetPartsLoader.describe(ServiceError.notFound))
  }

  @Test func aSetWithNoNumberIsNotLookedUp() async {
    let loader = SetPartsLoader()
    await loader.load(setNumber: "  ", catalog: PartsCatalog(failure: .badResponse(statusCode: 500)))
    #expect(loader.phase == .failed)
    #expect(loader.message == "Add the set's number to look up its parts.")
  }

  @Test func anEmptyListIsNotShownAsLoaded() async {
    let loader = SetPartsLoader()
    await loader.load(setNumber: "1", catalog: PartsCatalog(partsBySet: ["1": []]))
    #expect(loader.phase == .failed)
    #expect(loader.message != nil)
  }

  @Test func nothingIsShownBeforeALoad() {
    #expect(!SetPartsLoader().isShowing(setNumber: "75316"))
  }
}

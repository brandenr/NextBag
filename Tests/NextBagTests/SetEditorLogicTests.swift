import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

struct SavedSetStateTests {
  @Test func restorePutsBackEverythingASaveCanChange() throws {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", pieceCount: 544, buildProgress: 0.4, kind: .newBuild)
    container.mainContext.insert(set)
    set.bagCount = 5
    set.bagsDone = 2
    set.storageSpot = "Blue bin 3"
    set.instructionsRaw = "saved booklets"
    let checked = Date(timeIntervalSince1970: 1_000)
    set.instructionsCheckedAt = checked
    let saved = SavedSetState(set)

    set.name = "Changed"
    set.setNumber = "6000"
    set.theme = ""
    set.pieceCount = nil
    set.kindRawValue = SetKind.built.rawValue
    set.storageSpot = ""
    set.bagCount = 9
    set.bagsDone = 9
    set.buildProgress = 1
    set.instructionsRaw = ""
    set.instructionsCheckedAt = nil

    saved.restore()

    #expect(set.name == "Mandalorian Starfighter")
    #expect(set.setNumber == "75316")
    #expect(set.theme == "Star Wars")
    #expect(set.pieceCount == 544)
    #expect(set.kind == .newBuild)
    #expect(set.storageSpot == "Blue bin 3")
    #expect(set.bagCount == 5)
    #expect(set.bagsDone == 2)
    #expect(set.buildProgress == 0.4)
    #expect(set.instructionsRaw == "saved booklets")
    #expect(set.instructionsCheckedAt == checked)
  }
}

private nonisolated struct OneSetCatalog: PartialSetCatalog {
  var error: ServiceError?

  func set(number: String) async throws -> CatalogSet {
    if let error { throw error }
    return CatalogSet(setNumber: number, name: "Green Hill", theme: "Sonic", pieceCount: 1125)
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

struct CatalogDetailsFillTests {
  @Test func foundDetailsComeBackAndFillingIsSaidOnlyWhenUsed() async throws {
    let fill = CatalogDetailsFill()
    let details = try #require(await fill.details(for: "76994-1", from: OneSetCatalog(), hasKey: true, existingThemes: []))
    #expect(details.name == "Green Hill")
    #expect(details.theme == "Sonic")
    #expect(details.pieceCount == 1125)
    #expect(fill.message == nil)
    #expect(!fill.isFilling)

    fill.markFilled()
    #expect(fill.message == "Filled in from Rebrickable.")
    fill.clearMessage()
    #expect(fill.message == nil)
  }

  @Test func noKeyAsksForOne() async {
    let fill = CatalogDetailsFill()
    let catalog = OneSetCatalog(error: .notConfigured(feature: "Set lookup"))

    #expect(await fill.details(for: "1", from: catalog, hasKey: false, existingThemes: []) == nil)
    #expect(fill.needsKey)
    #expect(fill.message == "Looking up a set needs your Rebrickable key.")

    #expect(await fill.details(for: "1", from: catalog, hasKey: true, existingThemes: []) == nil)
    #expect(fill.message == "Rebrickable didn't accept your key. Check it in Settings.")
  }

  @Test func otherFailuresAreDescribed() async {
    let fill = CatalogDetailsFill()
    #expect(await fill.details(for: "1", from: OneSetCatalog(error: .notFound), hasKey: true, existingThemes: []) == nil)
    #expect(!fill.needsKey)
    #expect(fill.message == PhotoSetLookup.describe(ServiceError.notFound))
  }
}

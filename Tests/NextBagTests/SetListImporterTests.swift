import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

/// A catalog that knows a few sets, or fails every lookup with one error.
private nonisolated struct ImportCatalog: PartialSetCatalog {
  var known: [String: CatalogSet] = [:]
  var failure: ServiceError?

  func set(number: String) async throws -> CatalogSet {
    if let failure { throw failure }
    guard let found = known[number] else { throw ServiceError.notFound }
    return found
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

/// A catalog that, while it looks a set up, has the set added elsewhere, as
/// another window or iCloud sync would.
private nonisolated struct SyncingCatalog: PartialSetCatalog {
  let container: ModelContainer
  let arriving: String

  func set(number: String) async throws -> CatalogSet {
    let other = ModelContext(container)
    other.insert(LegoSet(setNumber: arriving, name: "From iCloud", theme: ""))
    try other.save()
    throw ServiceError.notFound
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

struct SetListImporterTests {
  private func makeContainer() throws -> ModelContainer {
    let schema = NextBagStore.schema
    return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  @Test func newSetsSkipOwnedNumbersAndRepeatedVariants() {
    let parsed = [
      ParsedSet(setNumber: "75316-1"),
      ParsedSet(setNumber: "10230-1"),
      ParsedSet(setNumber: "6038-1"),
      ParsedSet(setNumber: "6038-2"),
    ]
    let fresh = SetListImporter.newSets(parsed, existingNumbers: ["75316"])
    #expect(fresh.map(\.setNumber) == ["10230-1", "6038-1"])
  }

  @Test func importsNewSetsWithCatalogDetailsAndKeepsTheRest() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    context.insert(LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars"))
    try context.save()

    let catalog = ImportCatalog(known: [
      "10497-1": CatalogSet(setNumber: "10497-1", name: "Galaxy Explorer", theme: "star wars", pieceCount: 1254),
    ])
    let parsed = SetListParser.parse("75316\n10497\n99999 Mystery Box")
    let importer = SetListImporter(pace: .zero)
    await importer.importSets(parsed, kind: .built, catalog: catalog, into: context)

    #expect(importer.phase == .finished(.init(added: 2, skipped: 1, withoutDetails: 1)))
    let sets = try context.fetch(FetchDescriptor<LegoSet>(sortBy: [SortDescriptor(\.setNumber)]))
    #expect(sets.map(\.setNumber) == ["10497", "75316", "99999"])
    let explorer = try #require(sets.first)
    #expect(explorer.name == "Galaxy Explorer")
    // The theme takes the spelling already in the collection.
    #expect(explorer.theme == "Star Wars")
    #expect(explorer.pieceCount == 1254)
    #expect(explorer.kind == .built)
    #expect(sets.last?.name == "Mystery Box")
  }

  @Test func aRejectedKeyStillImportsTheNumbers() async throws {
    let container = try makeContainer()
    let importer = SetListImporter(pace: .zero)
    await importer.importSets(
      SetListParser.parse("10497 Galaxy Explorer\n21335"),
      kind: .project,
      catalog: ImportCatalog(failure: .notConfigured(feature: "Rebrickable key")),
      into: container.mainContext
    )

    #expect(importer.phase == .finished(.init(added: 2, skipped: 0, withoutDetails: 2)))
    let names = try container.mainContext.fetch(FetchDescriptor<LegoSet>()).map(\.name).sorted()
    #expect(names == ["Galaxy Explorer", "Set 21335"])
  }

  @Test func aSetAddedDuringTheLookupsIsNotAddedTwice() async throws {
    let container = try makeContainer()
    let importer = SetListImporter(pace: .zero)
    await importer.importSets(
      SetListParser.parse("21335"),
      kind: .project,
      catalog: SyncingCatalog(container: container, arriving: "21335"),
      into: container.mainContext
    )

    let numbers = try container.mainContext.fetch(FetchDescriptor<LegoSet>()).map(\.setNumber)
    #expect(numbers == ["21335"])
    if case .finished(let summary) = importer.phase {
      #expect(summary.added == 0)
      #expect(summary.skipped == 1)
    } else {
      Issue.record("The import didn't finish: \(importer.phase)")
    }
  }

  @Test func summariesReadAsOneLine() {
    #expect(SetListImporter.message(for: .init(added: 1)) == "Added 1 set.")
    #expect(SetListImporter.message(for: .init(added: 3, skipped: 2, withoutDetails: 1))
      == "Added 3 sets. 2 were already in your sets. 1 has only its number; edit it to fill in the rest.")
  }
}

import CoreData
import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

/// Keeps CloudKit/NextBag.ckdb in step with the SwiftData models. When a model
/// changes, copy the schema from this test's failure message into that file.
struct CloudKitSchemaTests {
  @Test func schemaFileMatchesModels() throws {
    let expected = try CloudKitSchemaFile.text(for: NextBagStore.Newest.models)
    let fileURL = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .appending(path: "../../CloudKit/NextBag.ckdb")
      .standardizedFileURL
    let committed = try String(contentsOf: fileURL, encoding: .utf8)

    #expect(committed == expected, "CloudKit/NextBag.ckdb is out of date. Replace it with:\n\(expected)")
  }

  /// The app opens its stores with the plan's newest schema, so the schema
  /// file and the plan describe the same models.
  @Test func theAppUsesThePlansNewestSchema() throws {
    let newest = try #require(NextBagMigrationPlan.schemas.last)
    #expect(newest.versionIdentifier == NextBagStore.Newest.versionIdentifier)
    let entities = Set(NextBagStore.schema.entities.map(\.name))
    #expect(entities == ["BuildLogEntry", "LegoSet", "SetPhoto", "WishlistItem"])
  }

  /// Version 1 stays frozen as it shipped, so stores made by the first
  /// builds still open through the plan.
  @Test func versionOneIsFrozen() throws {
    let entities = Schema(versionedSchema: NextBagSchemaV1.self).entities
    #expect(Set(entities.map(\.name)) == ["LegoSet", "SetPhoto"])
    let legoSet = try #require(entities.first { $0.name == "LegoSet" })
    #expect(!legoSet.attributes.contains { $0.name == "bagCount" })
  }

  /// Version 2's frozen copies must match the models that shipped in it, or
  /// stores made by those builds wouldn't be found as version 2.
  @Test func versionTwoIsFrozen() throws {
    let frozen = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV2.models))
    let shipped = try #require(NSManagedObjectModel.makeManagedObjectModel(for: [LegoSet.self, SetPhoto.self, BuildLogEntry.self]))
    #expect(frozen.entityVersionHashesByName == shipped.entityVersionHashesByName)
  }

  /// The wishlist is the only change in version 3, so every model from
  /// version 2 keeps its shape and older builds keep syncing.
  @Test func versionThreeOnlyAddsTheWishlist() throws {
    let two = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV2.models))
    let three = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV3.models))
    var added = three.entityVersionHashesByName
    added.removeValue(forKey: "WishlistItem")
    #expect(added == two.entityVersionHashesByName)
  }

  /// A store made by a version 2 build opens as version 3 with its sets.
  @Test func aVersionTwoStoreOpensAsVersionThree() throws {
    let folder = URL.temporaryDirectory.appending(path: "NextBagMigration-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let storeURL = folder.appending(path: "NextBag.store")

    try makeVersionTwoStore(at: storeURL)

    let schema = NextBagStore.schema
    let container = try ModelContainer(
      for: schema,
      migrationPlan: NextBagMigrationPlan.self,
      configurations: ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
    )
    let context = container.mainContext
    let sets = try context.fetch(FetchDescriptor<LegoSet>())
    #expect(sets.map(\.name) == ["Hive Crawler"])
    #expect(sets.first?.bagCount == 4)
    #expect(sets.first?.photos?.count == 1)
    #expect(sets.first?.logEntries?.count == 1)

    context.insert(WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars"))
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 1)
  }

  /// Writes a store with version 2's frozen models, as those builds did.
  private func makeVersionTwoStore(at url: URL) throws {
    let schema = Schema(versionedSchema: NextBagSchemaV2.self)
    let container = try ModelContainer(
      for: schema,
      configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
    )
    let context = ModelContext(container)
    let set = NextBagSchemaV2.LegoSet()
    set.setNumber = "70708-1"
    set.name = "Hive Crawler"
    set.bagCount = 4
    context.insert(set)
    let photo = NextBagSchemaV2.SetPhoto()
    photo.imageData = Data([0xFF, 0xD8])
    context.insert(photo)
    photo.legoSet = set
    let entry = NextBagSchemaV2.BuildLogEntry()
    entry.note = "Bag 1 done"
    context.insert(entry)
    entry.legoSet = set
    try context.save()
  }
}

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
    let shipped = try #require(NSManagedObjectModel.makeManagedObjectModel(
      for: [NextBagSchemaV3.LegoSet.self, NextBagSchemaV3.SetPhoto.self, NextBagSchemaV3.BuildLogEntry.self]
    ))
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

  /// Version 3's frozen copies must match the models that shipped in it:
  /// version 2's sets, photos and log entries, and today's wishlist.
  @Test func versionThreeIsFrozen() throws {
    let frozen = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV3.models))
    let live = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV5.models))
    let two = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV2.models))
    #expect(frozen.entityVersionHashesByName["LegoSet"] == two.entityVersionHashesByName["LegoSet"])
    for name in ["SetPhoto", "BuildLogEntry", "WishlistItem"] {
      #expect(frozen.entityVersionHashesByName[name] == live.entityVersionHashesByName[name], "\(name) changed")
    }
  }

  /// Version 4 only adds the missing minifigures to a set, so every other
  /// model keeps its shape and older builds keep syncing.
  @Test func versionFourOnlyAddsMissingMinifigures() throws {
    let three = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV3.models))
    let four = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV4.models))
    var unchanged = four.entityVersionHashesByName
    unchanged.removeValue(forKey: "LegoSet")
    var before = three.entityVersionHashesByName
    before.removeValue(forKey: "LegoSet")
    #expect(unchanged == before)

    let oldFields = Set(try #require(three.entitiesByName["LegoSet"]).attributesByName.keys)
    let newFields = Set(try #require(four.entitiesByName["LegoSet"]).attributesByName.keys)
    #expect(newFields.subtracting(oldFields) == ["missingMinifiguresRaw"])
    #expect(oldFields.isSubset(of: newFields))
  }

  /// Version 4's frozen copies must match the models that shipped in it:
  /// today's photos, log entries and wishlist (version 5 only changes sets).
  @Test func versionFourIsFrozen() throws {
    let frozen = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV4.models))
    let live = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV5.models))
    for name in ["SetPhoto", "BuildLogEntry", "WishlistItem"] {
      #expect(frozen.entityVersionHashesByName[name] == live.entityVersionHashesByName[name], "\(name) changed")
    }
  }

  /// Version 5 only adds the typed lists to a set, so every other model
  /// keeps its shape and older builds keep syncing.
  @Test func versionFiveOnlyAddsTypedLists() throws {
    let four = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV4.models))
    let five = try #require(NSManagedObjectModel.makeManagedObjectModel(for: NextBagSchemaV5.models))
    var unchanged = five.entityVersionHashesByName
    unchanged.removeValue(forKey: "LegoSet")
    var before = four.entityVersionHashesByName
    before.removeValue(forKey: "LegoSet")
    #expect(unchanged == before)

    let oldSet = try #require(four.entitiesByName["LegoSet"])
    let newSet = try #require(five.entitiesByName["LegoSet"])
    let added = Set(newSet.attributesByName.keys).subtracting(oldSet.attributesByName.keys)
    #expect(added == ["missingPartList", "missingMinifigureList", "instructionBooklets"])
    for (name, attribute) in oldSet.attributesByName {
      #expect(newSet.attributesByName[name]?.attributeType == attribute.attributeType, "\(name) changed")
    }
    // CloudKit needs every new field optional.
    for name in added {
      #expect(newSet.attributesByName[name]?.isOptional == true, "\(name) isn't optional")
    }
  }

  /// A store made by a version 2 build opens as the newest version with its sets.
  @Test func aVersionTwoStoreOpensAsTheNewestVersion() throws {
    let folder = URL.temporaryDirectory.appending(path: "NextBagMigration-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let storeURL = folder.appending(path: "NextBag.store")

    try makeOldStore(at: storeURL, models: NextBagSchemaV2.models)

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
    #expect(sets.first?.missingMinifigures.isEmpty == true)
    #expect(sets.first?.missingPartList == nil)

    LegoSet.syncTypedLists(in: context)
    #expect(sets.first?.missingPartList == [])
    #expect(sets.first?.instructionBooklets == [])

    context.insert(WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars"))
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 1)
  }

  /// A store made by a version 4 build (the latest TestFlight builds before
  /// the typed lists) opens as the newest version, and the typed lists fill
  /// in from the text.
  @Test func aVersionFourStoreOpensAndFillsTheTypedLists() throws {
    let folder = URL.temporaryDirectory.appending(path: "NextBagMigration-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let storeURL = folder.appending(path: "NextBag.store")

    try makeOldStore(at: storeURL, models: NextBagSchemaV4.models, missingMinifigures: "fig-1\t\t2")

    let schema = NextBagStore.schema
    let container = try ModelContainer(
      for: schema,
      migrationPlan: NextBagMigrationPlan.self,
      configurations: ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
    )
    let context = container.mainContext
    let set = try #require(try context.fetch(FetchDescriptor<LegoSet>()).first)
    #expect(set.missingMinifigures.count(for: "fig-1") == 2)
    #expect(set.missingMinifigureList == nil)

    LegoSet.syncTypedLists(in: context)
    #expect(set.missingMinifigureList == [MissingPartCount(partNumber: "fig-1", color: "", count: 2)])
    #expect(set.missingPartList == [])
    #expect(!context.hasChanges)
  }

  /// Writes a store with an older version's model, as those builds did. It uses
  /// Core Data objects, not the frozen classes, because making instances of
  /// a second class for the same entity can upset other tests running at
  /// the same time.
  private func makeOldStore(
    at url: URL,
    models: [any PersistentModel.Type],
    missingMinifigures: String? = nil
  ) throws {
    let frozen = try #require(NSManagedObjectModel.makeManagedObjectModel(for: models))
    let model = try #require(frozen.copy() as? NSManagedObjectModel)
    for entity in model.entities {
      entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
    }
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
    let store = try coordinator.addPersistentStore(type: .sqlite, at: url)
    defer { try? coordinator.remove(store) }
    let context = NSManagedObjectContext(.privateQueue)
    context.persistentStoreCoordinator = coordinator
    try context.performAndWait {
      let set = NSEntityDescription.insertNewObject(forEntityName: "LegoSet", into: context)
      set.setValue("70708-1", forKey: "setNumber")
      set.setValue("Hive Crawler", forKey: "name")
      set.setValue(4, forKey: "bagCount")
      if let missingMinifigures {
        set.setValue(missingMinifigures, forKey: "missingMinifiguresRaw")
      }
      let photo = NSEntityDescription.insertNewObject(forEntityName: "SetPhoto", into: context)
      photo.setValue(Data([0xFF, 0xD8]), forKey: "imageData")
      photo.setValue(set, forKey: "legoSet")
      let entry = NSEntityDescription.insertNewObject(forEntityName: "BuildLogEntry", into: context)
      entry.setValue("Bag 1 done", forKey: "note")
      entry.setValue(set, forKey: "legoSet")
      try context.save()
    }
  }
}

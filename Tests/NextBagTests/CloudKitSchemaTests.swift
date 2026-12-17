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
    #expect(entities == ["BuildLogEntry", "LegoSet", "SetPhoto"])
  }

  /// Version 1 stays frozen as it shipped, so stores made by the first
  /// builds still open through the plan.
  @Test func versionOneIsFrozen() throws {
    let entities = Schema(versionedSchema: NextBagSchemaV1.self).entities
    #expect(Set(entities.map(\.name)) == ["LegoSet", "SetPhoto"])
    let legoSet = try #require(entities.first { $0.name == "LegoSet" })
    #expect(!legoSet.attributes.contains { $0.name == "bagCount" })
  }
}

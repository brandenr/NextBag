import Foundation
import SwiftData
import Testing
@testable import NextBag

/// Keeps CloudKit/NextBag.ckdb in step with the SwiftData models. When a model
/// changes, copy the schema from this test's failure message into that file.
struct CloudKitSchemaTests {
  @Test func schemaFileMatchesModels() throws {
    let expected = try CloudKitSchemaFile.text(for: NextBagSchemaV1.models)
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
    #expect(newest.versionIdentifier == NextBagSchemaV1.versionIdentifier)
    let entities = Set(NextBagStore.schema.entities.map(\.name))
    #expect(entities == ["LegoSet", "SetPhoto"])
  }
}

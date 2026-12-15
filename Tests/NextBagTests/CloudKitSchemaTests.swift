import Foundation
import Testing
@testable import NextBag

/// Keeps CloudKit/NextBag.ckdb in step with the SwiftData models. When a model
/// changes, copy the schema from this test's failure message into that file.
struct CloudKitSchemaTests {
  @Test func schemaFileMatchesModels() throws {
    let expected = try CloudKitSchemaFile.text(for: [LegoSet.self, SetPhoto.self])
    let fileURL = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .appending(path: "../../CloudKit/NextBag.ckdb")
      .standardizedFileURL
    let committed = try String(contentsOf: fileURL, encoding: .utf8)

    #expect(committed == expected, "CloudKit/NextBag.ckdb is out of date. Replace it with:\n\(expected)")
  }
}

import CoreData
import Foundation
import SwiftData

/// Writes the CloudKit schema that SwiftData's CloudKit mirroring expects for a
/// set of models, in CloudKit Schema Language. Mirrors Apple's "Reading CloudKit
/// Records for Core Data" rules: record types and fields get a `CD_` prefix,
/// each type has `CD_entityName`, variable-length values get a `_ckAsset`
/// companion, and a to-one relationship stores the related record name.
enum CloudKitSchemaFile {
  struct UnsupportedModel: Error, CustomStringConvertible {
    let description: String
  }

  static func text(for types: [any PersistentModel.Type]) throws -> String {
    guard let model = NSManagedObjectModel.makeManagedObjectModel(for: types) else {
      throw UnsupportedModel(description: "SwiftData could not build a Core Data model for these types.")
    }
    let recordTypes = try model.entities
      .sorted { ($0.name ?? "") < ($1.name ?? "") }
      .map(recordType)
    return "DEFINE SCHEMA\n\n" + recordTypes.joined(separator: "\n\n") + "\n"
  }

  private static func recordType(_ entity: NSEntityDescription) throws -> String {
    let name = entity.name ?? ""
    // Subclass entities share the root entity's record type; add that mapping
    // (and check an exported schema) before using model inheritance.
    guard entity.superentity == nil else {
      throw UnsupportedModel(description: "\(name) inherits from another model.")
    }

    var fields = ["CD_entityName STRING"]
    for attribute in entity.attributesByName.values where !attribute.isTransient {
      fields += try attributeFields(attribute, in: name)
    }
    for relationship in entity.relationshipsByName.values {
      if relationship.isToMany {
        // The many side stores the key, so a one-to-many adds nothing here.
        // Many-to-many needs a CDMR record type, which this file doesn't write yet.
        if relationship.inverseRelationship?.isToMany ?? true {
          throw UnsupportedModel(description: "\(name).\(relationship.name) is many-to-many or has no inverse.")
        }
      } else {
        fields.append("CD_\(relationship.name) STRING")
      }
    }

    // Lets the CloudKit Console list records by type.
    let lines = [#""___recordID" REFERENCE QUERYABLE"#] + fields.sorted()
    return "    RECORD TYPE CD_\(name) (\n"
      + lines.map { "        \($0)" }.joined(separator: ",\n")
      + "\n    );"
  }

  private static func attributeFields(_ attribute: NSAttributeDescription, in entity: String) throws -> [String] {
    let field = "CD_\(attribute.name)"
    switch attribute.attributeType {
    case .stringAttributeType:
      return ["\(field) STRING", "\(field)_ckAsset ASSET"]
    case .binaryDataAttributeType, .transformableAttributeType:
      return ["\(field) BYTES", "\(field)_ckAsset ASSET"]
    case .integer16AttributeType, .integer32AttributeType, .integer64AttributeType, .booleanAttributeType:
      return ["\(field) INT64"]
    case .doubleAttributeType, .floatAttributeType:
      return ["\(field) DOUBLE"]
    case .dateAttributeType:
      return ["\(field) TIMESTAMP"]
    case .UUIDAttributeType, .URIAttributeType:
      return ["\(field) STRING"]
    default:
      throw UnsupportedModel(description: "\(entity).\(attribute.name) has a type this file doesn't map yet.")
    }
  }
}

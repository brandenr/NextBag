import Foundation
import SwiftData

/// The models as they shipped first, frozen. Every store opens through
/// `NextBagMigrationPlan`, so each model change is a new version with a
/// stage from the one before.
///
/// To change the models: copy the current model types into a new frozen
/// version like this one, add the next version with the live types, and add
/// a lightweight stage to the plan. CloudKit only takes additive changes: new
/// properties must be optional or have a default, and nothing may be renamed
/// or removed. Then update CloudKit/NextBag.ckdb.
enum NextBagSchemaV1: VersionedSchema {
  static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

  static var models: [any PersistentModel.Type] { [LegoSet.self, SetPhoto.self] }

  @Model
  final class LegoSet {
    var setNumber: String = ""
    var name: String = ""
    var theme: String = ""
    var pieceCount: Int?
    var buildProgress: Double = 0
    var kindRawValue: String = SetKind.project.rawValue
    var notes: String = ""
    var dateAdded: Date = Date.now
    var seedKey: String?

    @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
    var photos: [SetPhoto]? = []

    init() {}
  }

  @Model
  final class SetPhoto {
    @Attribute(.externalStorage)
    var imageData: Data = Data()
    var caption: String = ""
    var dateTaken: Date = Date.now
    var legoSet: LegoSet?

    init() {}
  }
}

/// Version 2 adds bag-by-bag progress, a storage spot, missing parts, when a
/// set was last worked on, and the build log. All additive.
enum NextBagSchemaV2: VersionedSchema {
  static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

  static var models: [any PersistentModel.Type] { [LegoSet.self, SetPhoto.self, BuildLogEntry.self] }
}

/// How stores move between schema versions.
enum NextBagMigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] { [NextBagSchemaV1.self, NextBagSchemaV2.self] }

  static var stages: [MigrationStage] {
    [.lightweight(fromVersion: NextBagSchemaV1.self, toVersion: NextBagSchemaV2.self)]
  }
}

/// The schema the app opens its stores with: the newest version in the plan.
enum NextBagStore {
  typealias Newest = NextBagSchemaV2
  static var schema: Schema { Schema(versionedSchema: Newest.self) }
}

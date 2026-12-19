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
public enum NextBagSchemaV1: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

  public static var models: [any PersistentModel.Type] { [LegoSet.self, SetPhoto.self] }

  @Model
  public final class LegoSet {
    public var setNumber: String = ""
    public var name: String = ""
    public var theme: String = ""
    public var pieceCount: Int?
    public var buildProgress: Double = 0
    public var kindRawValue: String = SetKind.project.rawValue
    public var notes: String = ""
    public var dateAdded: Date = Date.now
    public var seedKey: String?

    @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
    public var photos: [SetPhoto]? = []

    public init() {}
  }

  @Model
  public final class SetPhoto {
    @Attribute(.externalStorage)
    public var imageData: Data = Data()
    public var caption: String = ""
    public var dateTaken: Date = Date.now
    public var legoSet: LegoSet?

    public init() {}
  }
}

/// Versions 2 to 4 are in NextBagSchemaHistory.swift.

/// Version 5 adds typed copies of a set's text lists (`missingPartList`,
/// `missingMinifigureList`, `instructionBooklets`, issue 38). Additive.
public enum NextBagSchemaV5: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(5, 0, 0) }

  public static var models: [any PersistentModel.Type] {
    [LegoSet.self, SetPhoto.self, BuildLogEntry.self, WishlistItem.self]
  }
}

/// How stores move between schema versions.
public enum NextBagMigrationPlan: SchemaMigrationPlan {
  public static var schemas: [any VersionedSchema.Type] {
    [
      NextBagSchemaV1.self, NextBagSchemaV2.self, NextBagSchemaV3.self, NextBagSchemaV4.self,
      NextBagSchemaV5.self,
    ]
  }

  public static var stages: [MigrationStage] {
    [
      .lightweight(fromVersion: NextBagSchemaV1.self, toVersion: NextBagSchemaV2.self),
      .lightweight(fromVersion: NextBagSchemaV2.self, toVersion: NextBagSchemaV3.self),
      .lightweight(fromVersion: NextBagSchemaV3.self, toVersion: NextBagSchemaV4.self),
      .lightweight(fromVersion: NextBagSchemaV4.self, toVersion: NextBagSchemaV5.self),
    ]
  }
}

/// The schema the app opens its stores with: the newest version in the plan.
public enum NextBagStore {
  public typealias Newest = NextBagSchemaV5
  public static var schema: Schema { Schema(versionedSchema: Newest.self) }
}

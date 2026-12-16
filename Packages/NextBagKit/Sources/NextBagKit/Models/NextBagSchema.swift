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

/// Version 2 adds bag-by-bag progress, a storage spot, missing parts, when a
/// set was last worked on, and the build log. All additive.
public enum NextBagSchemaV2: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

  public static var models: [any PersistentModel.Type] { [LegoSet.self, SetPhoto.self, BuildLogEntry.self] }
}

/// How stores move between schema versions.
public enum NextBagMigrationPlan: SchemaMigrationPlan {
  public static var schemas: [any VersionedSchema.Type] { [NextBagSchemaV1.self, NextBagSchemaV2.self] }

  public static var stages: [MigrationStage] {
    [.lightweight(fromVersion: NextBagSchemaV1.self, toVersion: NextBagSchemaV2.self)]
  }
}

/// The schema the app opens its stores with: the newest version in the plan.
public enum NextBagStore {
  public typealias Newest = NextBagSchemaV2
  public static var schema: Schema { Schema(versionedSchema: Newest.self) }
}

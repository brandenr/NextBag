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
/// set was last worked on, and the build log. All additive. Frozen as it
/// shipped (`CloudKitSchemaTests` checks it still matches the live models'
/// hashes for these types), so stores made by builds before the wishlist
/// still open through the plan.
public enum NextBagSchemaV2: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

  public static var models: [any PersistentModel.Type] { [LegoSet.self, SetPhoto.self, BuildLogEntry.self] }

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
    public var bagCount: Int = 0
    public var bagsDone: Int = 0
    public var storageSpot: String = ""
    public var lastWorkedOn: Date?
    public var missingPartsRaw: String = ""
    public var instructionsRaw: String = ""
    public var instructionsCheckedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
    public var photos: [SetPhoto]? = []

    @Relationship(deleteRule: .cascade, inverse: \BuildLogEntry.legoSet)
    public var logEntries: [BuildLogEntry]? = []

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

  @Model
  public final class BuildLogEntry {
    public var loggedAt: Date = Date.now
    public var note: String = ""
    @Attribute(.externalStorage)
    public var imageData: Data?
    public var legoSet: LegoSet?

    public init() {}
  }
}

/// Version 3 adds the wishlist (`WishlistItem`), a model of its own so the
/// collection's counts, sorting and progress don't change. Additive. Frozen
/// as it shipped (`CloudKitSchemaTests` checks it against version 2 and the
/// live models), so stores made by builds before minifigures still open.
public enum NextBagSchemaV3: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

  public static var models: [any PersistentModel.Type] {
    [LegoSet.self, SetPhoto.self, BuildLogEntry.self, WishlistItem.self]
  }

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
    public var bagCount: Int = 0
    public var bagsDone: Int = 0
    public var storageSpot: String = ""
    public var lastWorkedOn: Date?
    public var missingPartsRaw: String = ""
    public var instructionsRaw: String = ""
    public var instructionsCheckedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
    public var photos: [SetPhoto]? = []

    @Relationship(deleteRule: .cascade, inverse: \BuildLogEntry.legoSet)
    public var logEntries: [BuildLogEntry]? = []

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

  @Model
  public final class BuildLogEntry {
    public var loggedAt: Date = Date.now
    public var note: String = ""
    @Attribute(.externalStorage)
    public var imageData: Data?
    public var legoSet: LegoSet?

    public init() {}
  }

  @Model
  public final class WishlistItem {
    public var setNumber: String = ""
    public var name: String = ""
    public var theme: String = ""
    public var year: Int?
    public var pieceCount: Int?
    public var catalogImageURL: String = ""
    @Attribute(.externalStorage)
    public var picture: Data?
    public var note: String = ""
    public var priorityRawValue: Int = WishlistPriority.medium.rawValue
    public var dateAdded: Date = Date.now
    public var entryID: UUID = UUID()
    public var targetPrice: Double?
    public var retailPrice: Double?
    public var currencyCode: String = ""
    public var priceCheckedAt: Date?

    public init() {}
  }
}

/// Version 4 adds the minifigures a set no longer has
/// (`LegoSet.missingMinifiguresRaw`, issue 37). Additive.
public enum NextBagSchemaV4: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }

  public static var models: [any PersistentModel.Type] {
    [LegoSet.self, SetPhoto.self, BuildLogEntry.self, WishlistItem.self]
  }
}

/// How stores move between schema versions.
public enum NextBagMigrationPlan: SchemaMigrationPlan {
  public static var schemas: [any VersionedSchema.Type] {
    [NextBagSchemaV1.self, NextBagSchemaV2.self, NextBagSchemaV3.self, NextBagSchemaV4.self]
  }

  public static var stages: [MigrationStage] {
    [
      .lightweight(fromVersion: NextBagSchemaV1.self, toVersion: NextBagSchemaV2.self),
      .lightweight(fromVersion: NextBagSchemaV2.self, toVersion: NextBagSchemaV3.self),
      .lightweight(fromVersion: NextBagSchemaV3.self, toVersion: NextBagSchemaV4.self),
    ]
  }
}

/// The schema the app opens its stores with: the newest version in the plan.
public enum NextBagStore {
  public typealias Newest = NextBagSchemaV4
  public static var schema: Schema { Schema(versionedSchema: Newest.self) }
}

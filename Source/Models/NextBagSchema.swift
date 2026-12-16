import SwiftData

/// The models as they shipped first. Every store opens through
/// `NextBagMigrationPlan`, so a later model change can be added as a new
/// version with a stage from this one.
///
/// To change the models: copy the current model types into this enum as
/// they are (so this version stays frozen), add `NextBagSchemaV2` with the
/// new ones, and add a lightweight stage to the plan. CloudKit only takes
/// additive changes: new properties must be optional or have a default, and
/// nothing may be renamed or removed. Then update CloudKit/NextBag.ckdb.
enum NextBagSchemaV1: VersionedSchema {
  static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

  static var models: [any PersistentModel.Type] { [LegoSet.self, SetPhoto.self] }
}

/// How stores move between schema versions. One version so far, so no stages.
enum NextBagMigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] { [NextBagSchemaV1.self] }

  static var stages: [MigrationStage] { [] }
}

/// The schema the app opens its stores with: the newest version in the plan.
enum NextBagStore {
  static var schema: Schema { Schema(versionedSchema: NextBagSchemaV1.self) }
}

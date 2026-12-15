import Foundation
import OSLog
import SwiftData

enum SeedImporter {
  static let didSeedKey = "didSeedOwnedSets"
  private static let logger = Logger(subsystem: "com.goplaysoftware.brickrebuild", category: "Seed")

  /// Inserts the owned-set list once, and only into an empty library.
  @MainActor
  static func seedIfNeeded(_ context: ModelContext, defaults: UserDefaults = .standard) {
    guard !defaults.bool(forKey: didSeedKey) else { return }
    do {
      guard try context.fetchCount(FetchDescriptor<LegoSet>()) == 0 else {
        defaults.set(true, forKey: didSeedKey)
        return
      }
      for seed in OwnedSetSeed.sets {
        context.insert(LegoSet(setNumber: seed.number, name: seed.name, theme: seed.theme))
      }
      try context.save()
      defaults.set(true, forKey: didSeedKey)
    } catch {
      context.rollback()
      logger.error("Seeding owned sets failed: \(error.localizedDescription, privacy: .public)")
    }
  }
}

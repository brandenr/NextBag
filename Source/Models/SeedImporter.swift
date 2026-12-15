import Foundation
import OSLog
import SwiftData

/// The fields used to pick which copy of a seeded set to keep.
protocol SeedMergeCandidate {
  var buildProgress: Double { get }
  var photoCount: Int { get }
  var dateAdded: Date { get }
}

extension LegoSet: SeedMergeCandidate {
  var photoCount: Int { photos?.count ?? 0 }
}

enum SeedImporter {
  static let didSeedKey = "didSeedOwnedSets"
  private static let logger = Logger(subsystem: "com.goplaysoftware.brickrebuild", category: "Seed")

  static func key(for seed: SeedSet) -> String {
    "\(seed.number)|\(seed.name)"
  }

  /// Inserts the owned-set list once per device, and only into an empty library.
  /// A second device can seed before iCloud delivers the first one's sets;
  /// `mergeSeededDuplicates` cleans that up once both copies have synced.
  @MainActor
  static func seedIfNeeded(_ context: ModelContext, defaults: UserDefaults = .standard) {
    guard !defaults.bool(forKey: didSeedKey) else { return }
    do {
      guard try context.fetchCount(FetchDescriptor<LegoSet>()) == 0 else {
        defaults.set(true, forKey: didSeedKey)
        return
      }
      for seed in OwnedSetSeed.sets {
        context.insert(LegoSet(setNumber: seed.number, name: seed.name, theme: seed.theme, seedKey: key(for: seed)))
      }
      try context.save()
      defaults.set(true, forKey: didSeedKey)
    } catch {
      context.rollback()
      logger.error("Seeding owned sets failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Merges seeded sets that exist more than once, keeping the copy with the most
  /// work in it and moving the other copies' photos and notes onto it.
  @MainActor
  static func mergeSeededDuplicates(_ context: ModelContext) {
    do {
      let seeded = try context.fetch(FetchDescriptor<LegoSet>(predicate: #Predicate { $0.seedKey != nil }))
      let groups = Dictionary(grouping: seeded) { $0.seedKey ?? "" }.values.filter { $0.count > 1 }
      guard !groups.isEmpty else { return }
      for group in groups {
        guard let keeper = preferredCopy(in: group) else { continue }
        for duplicate in group where duplicate !== keeper {
          for photo in duplicate.photos ?? [] {
            photo.legoSet = keeper
          }
          let extraNotes = duplicate.notes.trimmingCharacters(in: .whitespacesAndNewlines)
          if !extraNotes.isEmpty, !keeper.notes.contains(extraNotes) {
            keeper.notes = keeper.notes.isEmpty ? extraNotes : keeper.notes + "\n\n" + extraNotes
          }
          keeper.pieceCount = keeper.pieceCount ?? duplicate.pieceCount
          context.delete(duplicate)
        }
      }
      try context.save()
    } catch {
      context.rollback()
      logger.error("Merging seeded duplicates failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Most progress wins, then most photos, then the oldest copy.
  static func preferredCopy<Item: SeedMergeCandidate>(in items: [Item]) -> Item? {
    items.min { lhs, rhs in
      if lhs.buildProgress != rhs.buildProgress { return lhs.buildProgress > rhs.buildProgress }
      if lhs.photoCount != rhs.photoCount { return lhs.photoCount > rhs.photoCount }
      return lhs.dateAdded < rhs.dateAdded
    }
  }
}

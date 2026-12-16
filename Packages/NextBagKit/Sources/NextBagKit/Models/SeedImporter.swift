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

/// Early builds imported a starting set list on first launch. The app now
/// starts empty, but libraries that two devices both seeded can still hold
/// duplicates (marked by `LegoSet.seedKey`), so this merges them.
public enum SeedImporter {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Seed")

  /// Merges seeded sets that exist more than once, keeping the copy with the most
  /// work in it and moving the other copies' photos and notes onto it.
  public static func mergeSeededDuplicates(_ context: ModelContext) {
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
          // Build log entries would cascade-delete with the copy.
          for entry in duplicate.logEntries ?? [] {
            entry.legoSet = keeper
          }
          let extraNotes = duplicate.notes.trimmingCharacters(in: .whitespacesAndNewlines)
          if !extraNotes.isEmpty, !keeper.notes.contains(extraNotes) {
            keeper.notes = keeper.notes.isEmpty ? extraNotes : keeper.notes + "\n\n" + extraNotes
          }
          keeper.pieceCount = keeper.pieceCount ?? duplicate.pieceCount
          keeper.takeDetailsMissing(from: duplicate)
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

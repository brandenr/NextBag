import Foundation
import OSLog
import SwiftData

/// Adding to the wishlist and keeping one entry per set.
public enum Wishlist {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Wishlist")

  /// What `add` did.
  public enum AddOutcome {
    /// A new entry was saved.
    case added(WishlistItem)
    /// The set was on the list already, so nothing changed.
    case alreadyListed(WishlistItem)

    public var item: WishlistItem {
      switch self {
      case .added(let item), .alreadyListed(let item): item
      }
    }
  }

  /// The entry for a set number, if the list has one ("75316" matches "75316-1").
  public static func entry(for setNumber: String, in items: some Sequence<WishlistItem>) -> WishlistItem? {
    OwnedSetMatcher.firstMatch(for: setNumber, in: items, number: \.setNumber)
  }

  /// Saves a catalog set to the wishlist, or returns its entry when
  /// `existing` (the list as shown) has it already. Throws when the save
  /// fails, after taking the unsaved entry back out.
  @discardableResult
  public static func add(_ catalogSet: CatalogSet, to context: ModelContext, existing: some Sequence<WishlistItem>) throws -> AddOutcome {
    if let listed = entry(for: catalogSet.setNumber, in: existing) {
      return .alreadyListed(listed)
    }
    let item = WishlistItem(catalogSet)
    context.insert(item)
    do {
      try context.save()
    } catch {
      logger.error("Saving a wishlist set failed: \(error.localizedDescription, privacy: .public)")
      context.delete(item)
      throw error
    }
    return .added(item)
  }

  /// Saves a new priority and note for an entry. Throws when the save
  /// fails, after putting the entry back as it was.
  public static func update(_ item: WishlistItem, priority: WishlistPriority, note: String, in context: ModelContext) throws {
    let before = (priority: item.priority, note: item.note)
    item.priority = priority
    item.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      try context.save()
    } catch {
      logger.error("Saving a wishlist set failed: \(error.localizedDescription, privacy: .public)")
      item.priority = before.priority
      item.note = before.note
      throw error
    }
  }

  /// The entry to keep sorts first, by `entryID`, which every device sees
  /// the same, so no two devices keep different entries. (Dates can't
  /// decide it: iCloud stores them less precisely than the device that
  /// made them.) The keeper takes the earliest date added.
  static func keptFirst(_ lhs: WishlistItem, _ rhs: WishlistItem) -> Bool {
    lhs.entryID.uuidString < rhs.entryID.uuidString
  }

  /// Merges entries for the same set, which two devices can make before
  /// they sync. Keeps one by `keptFirst` and folds the others into it.
  public static func mergeDuplicates(_ context: ModelContext) {
    do {
      let items = try context.fetch(FetchDescriptor<WishlistItem>())
      let groups = Dictionary(grouping: items.filter { !$0.setNumber.isEmpty }) { OwnedSetMatcher.normalized($0.setNumber) }
        .values
        .filter { $0.count > 1 }
      guard !groups.isEmpty else { return }
      for group in groups {
        let ordered = group.sorted(by: keptFirst)
        guard let keeper = ordered.first else { continue }
        for duplicate in ordered.dropFirst() {
          keeper.absorb(duplicate)
          context.delete(duplicate)
        }
      }
      try context.save()
    } catch {
      context.rollback()
      logger.error("Merging wishlist duplicates failed: \(error.localizedDescription, privacy: .public)")
    }
  }
}

extension WishlistItem {
  /// Takes what a duplicate entry adds: the earlier date, the higher priority, its note,
  /// and any detail, picture or price this entry is missing.
  func absorb(_ other: WishlistItem) {
    dateAdded = min(dateAdded, other.dateAdded)
    priority = max(priority, other.priority)
    let extraNote = other.note.trimmingCharacters(in: .whitespacesAndNewlines)
    if !extraNote.isEmpty, !note.contains(extraNote) {
      note = note.isEmpty ? extraNote : note + "\n\n" + extraNote
    }
    if name.isEmpty { name = other.name }
    if theme.isEmpty { theme = other.theme }
    if catalogImageURL.isEmpty { catalogImageURL = other.catalogImageURL }
    year = year ?? other.year
    pieceCount = pieceCount ?? other.pieceCount
    if picture == nil { picture = other.picture }
    takePrices(from: other)
  }

  /// Prices only mean something in their currency, so they move with it.
  private func takePrices(from other: WishlistItem) {
    let otherHasPrices = other.targetPrice != nil || other.retailPrice != nil
    if targetPrice == nil, retailPrice == nil, otherHasPrices {
      targetPrice = other.targetPrice
      retailPrice = other.retailPrice
      priceCheckedAt = other.priceCheckedAt
      currencyCode = other.currencyCode
    } else if currencyCode == other.currencyCode {
      targetPrice = targetPrice ?? other.targetPrice
      if retailPrice == nil, other.retailPrice != nil {
        retailPrice = other.retailPrice
        priceCheckedAt = other.priceCheckedAt
      }
    }
  }
}

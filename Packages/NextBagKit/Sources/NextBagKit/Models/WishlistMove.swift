import Foundation
import OSLog
import SwiftData

/// Moving a wishlist set into the collection ("Got It", issue 26). Built
/// when the person taps Got It, while the entry is live, so the add form
/// never reads the entry again after the save deletes it.
public struct WishlistMove: Identifiable {
  public let item: WishlistItem
  /// The set as the catalog describes it, for fetching its picture later.
  public let catalogSet: CatalogSet
  /// The add form's opening details: the catalog's details as a New Build,
  /// so bag tracking is ready. Built the same way as the catalog page's
  /// Add to Collection draft.
  public let draft: SetDetailsDraft
  public let id: PersistentIdentifier

  /// - Parameter existingThemes: the collection's themes, so the draft
  ///   takes an existing theme's spelling.
  public init(_ item: WishlistItem, existingThemes: [String] = []) {
    self.item = item
    catalogSet = item.catalogSet
    draft = SetDetailsDraft(catalogSet, existingThemes: existingThemes, kind: .newBuild)
    id = item.persistentModelID
  }

  /// Stages the move onto `newSet`, which must be inserted in `context`
  /// already: the entry's stored picture becomes the set's catalog picture
  /// (only when the set kept the entry's number) and the entry is deleted.
  /// Nothing is saved, so the caller saves the new set and the move in one
  /// save, and rolls back when it fails. Returns false, staging nothing, when
  /// the set is no longer on the wishlist (removed here or on another device).
  @discardableResult
  public func stage(into newSet: LegoSet, in context: ModelContext) -> Bool {
    guard let entry = currentEntry(in: context) else { return false }
    if let picture = entry.picture, OwnedSetMatcher.isSameSet(newSet.setNumber, entry.setNumber) {
      let photo = SetPhoto(imageData: picture, caption: SetPictureRules.catalogCaption)
      context.insert(photo)
      photo.legoSet = newSet
    }
    context.delete(entry)
    return true
  }

  /// The entry Got It was tapped on, or, when a sync merge folded it into
  /// another device's entry for the same set while the form was open, that
  /// entry. Nil when the set has left the wishlist.
  private func currentEntry(in context: ModelContext) -> WishlistItem? {
    if !item.isGone { return item }
    do {
      return Wishlist.entry(for: catalogSet.setNumber, in: try context.fetch(FetchDescriptor<WishlistItem>()))
    } catch {
      Self.logger.error("Finding the wishlist entry to move failed: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Wishlist")
}

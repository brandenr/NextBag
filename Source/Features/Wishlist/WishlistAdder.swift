import NextBagKit
import SwiftData

/// Saves catalog sets to the wishlist and gives each new entry the
/// catalog's picture, so the list shows it offline. Shared by the catalog
/// set page and the Find a Set results.
struct WishlistAdder {
  let context: ModelContext
  let services: AppServices

  /// Adds the set, or returns its entry when `existing` (the list as shown)
  /// has it already. Nil when the save failed; `Wishlist.add` logs why.
  @discardableResult
  func add(_ catalogSet: CatalogSet, existing: [WishlistItem]) -> Wishlist.AddOutcome? {
    let outcome: Wishlist.AddOutcome
    do {
      outcome = try Wishlist.add(catalogSet, to: context, existing: existing)
    } catch {
      // Already logged by `Wishlist.add`.
      return nil
    }
    if case .added(let item) = outcome {
      let source = CatalogPictureFetcher(
        catalog: services.catalog,
        http: services.http,
        maxEdge: WishlistItem.pictureEdge
      )
      Task {
        await CatalogSetPicture.attach(catalogSet, to: item, using: source)
      }
    }
    return outcome
  }
}

extension ModelContext {
  /// Takes a set off the wishlist, with Undo offered for a few seconds.
  func removeFromWishlist(_ item: WishlistItem, through pendingDeletes: PendingDeletes?) {
    deleteWithUndo(
      [item],
      message: String(localized: "\(item.name) removed from wishlist"),
      describing: "wishlist sets",
      through: pendingDeletes
    )
  }
}

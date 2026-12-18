import Foundation
import NextBagKit
import SwiftData

/// Saves catalog sets to the wishlist and gives each new entry the
/// catalog's picture, so the list shows it offline. Shared by the catalog
/// set page and the Find a Set results.
struct WishlistAdder {
  let context: ModelContext
  let services: AppServices
  let pendingDeletes: PendingDeletes?

  /// Adds the set, or returns its entry when the wishlist has it already.
  /// An entry waiting out its Undo window after Remove comes back (its
  /// removal undone) rather than a second entry being saved. Nil when the
  /// save failed; `Wishlist.add` logs why.
  ///
  /// - Parameter wishlist: every entry, including any waiting to be removed.
  @discardableResult
  func add(_ catalogSet: CatalogSet, wishlist: [WishlistItem]) -> Wishlist.AddOutcome? {
    if let pendingDeletes,
       let removing = Wishlist.entry(for: catalogSet.setNumber, in: wishlist.filter { pendingDeletes.isHidden($0.persistentModelID) }) {
      pendingDeletes.undo()
      return .alreadyListed(removing)
    }
    let outcome: Wishlist.AddOutcome
    do {
      outcome = try Wishlist.add(catalogSet, to: context, existing: wishlist.leavingOutPendingDeletes(pendingDeletes))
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

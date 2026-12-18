import NextBagKit

extension SetEditorView {
  /// What the form is for: adding a set (blank, prefilled, or moved from
  /// the wishlist) or editing one.
  enum Mode {
    case add
    /// Adds a set whose details are filled in already, such as one picked
    /// from the catalog. The person can still change them, and Cancel saves
    /// nothing.
    case addPrefilled(SetDetailsDraft)
    /// Adds a wishlist set, prefilled from its entry. Saving takes it off
    /// the wishlist in the same save; Cancel changes neither list.
    case moveFromWishlist(WishlistMove)
    case edit(LegoSet)

    /// The details the form opens with.
    var openingDraft: SetDetailsDraft {
      switch self {
      case .add: SetDetailsDraft()
      case .addPrefilled(let draft): draft
      case .moveFromWishlist(let move): move.draft
      case .edit(let set): SetDetailsDraft(set)
      }
    }

    /// The wishlist move this add makes, if any.
    var wishlistMove: WishlistMove? {
      if case .moveFromWishlist(let move) = self { return move }
      return nil
    }

    var isAdding: Bool {
      if case .edit = self { return false }
      return true
    }

    /// Only a blank add offers to find the set from a photo of its pieces;
    /// a prefilled one already knows the set.
    var offersPhotoLookup: Bool {
      if case .add = self { return true }
      return false
    }
  }
}

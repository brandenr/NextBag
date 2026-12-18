import NextBagKit
import SwiftUI

/// "Got It": the add form prefilled from a wishlist set as a New Build.
/// Adding moves the set into the collection in one save (the entry leaves
/// the wishlist and its stored picture becomes the set's catalog picture);
/// Cancel changes neither list. Shared by the wishlist's rows and the
/// catalog set page.
struct WishlistGotItSheet: View {
  let move: WishlistMove
  /// Called with the new set after the save, to celebrate or open it.
  var onMoved: (LegoSet) -> Void = { _ in }

  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?

  var body: some View {
    SetEditorView(mode: .moveFromWishlist(move), onAdd: moved)
  }

  private func moved(_ newSet: LegoSet) {
    // A no-op when the entry's picture came along; otherwise (it hadn't
    // downloaded yet) the catalog's picture is fetched, as for any add.
    CatalogSetPicture.startAttaching(move.catalogSet, to: newSet, services: serviceSettings?.services ?? services)
    onMoved(newSet)
  }
}

extension View {
  /// Shows the Got It form for the move in `move`, if any.
  func wishlistGotItSheet(_ move: Binding<WishlistMove?>, onMoved: @escaping (LegoSet) -> Void = { _ in }) -> some View {
    sheet(item: move) { move in
      WishlistGotItSheet(move: move, onMoved: onMoved)
    }
  }
}

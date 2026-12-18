import NextBagKit
import SwiftData
import SwiftUI

/// The page for any set in the catalog, owned or not: its picture and
/// facts, whether the collection has it, its instructions and parts list.
/// Nothing is saved until the person adds the set through `SetEditorView`,
/// where Cancel still saves nothing.
///
/// Instructions and the parts list are the same sections the owned set page
/// uses, by set number, so a lookup works the same on both pages.
struct CatalogSetView: View {
  let catalogSet: CatalogSet
  /// Opens the collection's copy of the set. Nil leaves that button out.
  var onOpenOwned: ((LegoSet) -> Void)?

  @Environment(\.modelContext) private var modelContext
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \LegoSet.name) private var allSets: [LegoSet]
  @Query(sort: \WishlistItem.dateAdded) private var wishlist: [WishlistItem]
  @State private var isAdding = false
  /// Counts adds, so each one sets off a brick burst.
  @State private var adds = 0
  @State private var openBooklet: InstructionBooklet?
  @State private var editingWishlistItem: WishlistItem?

  init(catalogSet: CatalogSet, onOpenOwned: ((LegoSet) -> Void)? = nil) {
    self.catalogSet = catalogSet
    self.onOpenOwned = onOpenOwned
  }

  /// The settings' services pick up a key added while the page is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }

  var body: some View {
    let ownedSet = ownedCopy
    SetPageColumns {
      CatalogSetSummarySection(catalogSet: catalogSet)
      CatalogSetCollectionSection(
        ownedSet: ownedSet,
        adds: adds,
        onAdd: { isAdding = true },
        onOpen: onOpenOwned
      )
      CatalogSetWishlistSection(
        entry: wishlistEntry,
        onAdd: addToWishlist,
        onEdit: { editingWishlistItem = $0 },
        onRemove: { modelContext.removeFromWishlist($0, through: pendingDeletes) }
      )
      // Later issues add store links (27) and the retail price (28) beside this.
    } trailing: {
      InstructionsSection(setNumber: catalogSet.setNumber, onOpen: { openBooklet = $0 })
      PartsListSection(setNumber: catalogSet.setNumber)
    }
    .navigationTitle(catalogSet.name)
    .sheet(isPresented: $isAdding) {
      SetEditorView(mode: .addPrefilled(draft), onAdd: added)
    }
    .sheet(item: $editingWishlistItem) { item in
      WishlistItemEditor(item: item)
    }
    .instructionsViewer(booklet: $openBooklet)
  }

  /// The collection's copy of this set, leaving out one waiting to be deleted.
  private var ownedCopy: LegoSet? {
    OwnedSetMatcher.firstMatch(
      for: catalogSet.setNumber,
      in: allSets.leavingOutPendingDeletes(pendingDeletes),
      number: { $0.setNumber }
    )
  }

  /// The wishlist's entry for this set, leaving out one waiting to be removed.
  private var wishlistEntry: WishlistItem? {
    Wishlist.entry(for: catalogSet.setNumber, in: wishlist.leavingOutPendingDeletes(pendingDeletes))
  }

  private func addToWishlist() {
    let items = wishlist.leavingOutPendingDeletes(pendingDeletes)
    WishlistAdder(context: modelContext, services: currentServices).add(catalogSet, existing: items)
  }

  /// The catalog's details, with the theme spelled as the collection already has it.
  private var draft: SetDetailsDraft {
    SetDetailsDraft(catalogSet, existingThemes: SetDetailsDraft.themeChoices(from: allSets.map(\.theme)))
  }

  private func added(_ newSet: LegoSet) {
    adds += 1
    let source = CatalogPictureFetcher(catalog: currentServices.catalog, http: currentServices.http)
    let catalogSet = catalogSet
    Task {
      await CatalogSetPicture.attach(catalogSet, to: newSet, using: source)
    }
  }
}

#Preview(traits: .sampleData) {
  NavigationStack {
    CatalogSetView(catalogSet: CatalogSet(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", year: 2021, pieceCount: 544))
  }
}

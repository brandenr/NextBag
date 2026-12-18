import NextBagKit
import SwiftData
import SwiftUI

/// The sets the person wants, kept apart from the collection and synced
/// through iCloud. Grouped and sorted by `WishlistOrganizer`; a set opens
/// its catalog page. Got It (row menu or swipe) moves a set you don't own
/// yet into the collection. Share sends the list as text (issue 31).
/// Shown as a sheet with its own navigation stack and Done button.
struct WishlistView: View {
  /// Called with an owned set the user opens from a catalog page, after
  /// which the sheet closes. Nil leaves that button out.
  var onOpenOwned: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(RetailPriceLookup.self) private var retailPrices: RetailPriceLookup?
  @Query(sort: \WishlistItem.dateAdded) private var allItems: [WishlistItem]
  /// The collection, to leave Got It off sets already owned and to spell
  /// a moved set's theme the way the collection does.
  @Query private var collection: [LegoSet]
  @AppStorage(SettingsKey.wishlistSortOrder) private var sortOrder: WishlistSortOrder = .priority
  @State private var searchText = ""
  /// The catalog pages pushed over the list.
  @State private var path: [CatalogSet] = []
  @State private var editingItem: WishlistItem?
  @State private var gotIt: WishlistMove?
  /// Counts Got It moves; each one bursts bricks over the list.
  @State private var moves = 0

  init(onOpenOwned: ((LegoSet) -> Void)? = nil) {
    self.onOpenOwned = onOpenOwned
  }

  /// The wishlist, leaving out a set waiting to be removed.
  private var items: [WishlistItem] { allItems.leavingOutPendingDeletes(pendingDeletes) }

  var body: some View {
    let items = items
    let owned = ownedSetNumbers
    let sections = WishlistOrganizer.sections(
      for: WishlistOrganizer.search(items, query: searchText),
      order: sortOrder
    )
    NavigationStack(path: $path) {
      List {
        ForEach(sections) { section in
          Section {
            ForEach(section.items) { item in
              row(item, isOwned: owned.contains(OwnedSetMatcher.normalized(item.setNumber)))
            }
          } header: {
            SectionHeader(title: section.title, count: section.items.count, isTheme: sortOrder == .theme)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .overlay { emptyState(isEmpty: items.isEmpty, hasResults: !sections.isEmpty) }
      .brickBurst(trigger: moves)
      .task(id: serviceSettings?.bricksetKey) { await refreshPrices() }
      .searchable(text: $searchText, prompt: "Name, number, theme or note")
      .navigationTitle("Wishlist")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .navigationDestination(for: CatalogSet.self) { catalogSet in
        CatalogSetView(catalogSet: catalogSet, onOpenOwned: openOwned)
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Done") { dismiss() }
        }
        ToolbarItem {
          shareButton(items)
        }
        ToolbarItem {
          sortMenu(hasPrices: WishlistOrganizer.hasPrices(items))
        }
      }
    }
    .sheet(item: $editingItem) { item in
      WishlistItemEditor(item: item)
    }
    .wishlistGotItSheet($gotIt) { _ in moves += 1 }
    .undoToastInSheet()
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }

  // MARK: Rows

  /// A plain button, so a tap opens only this row. Got It is left off a set
  /// the collection has already.
  private func row(_ item: WishlistItem, isOwned: Bool) -> some View {
    Button { path.append(item.catalogSet) } label: {
      WishlistRow(item: item, status: retailStatus(of: item))
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows the set's details")
    .listRowBackground(BrickPalette.tile)
    .contextMenu {
      if !isOwned {
        Button("Got It", systemImage: "gift") { moveToCollection(item) }
      }
      StoreLinksMenu(setNumber: item.setNumber, name: item.name)
      WishlistPriorityPicker(selection: priority(of: item))
      Button("Edit Note…", systemImage: "square.and.pencil") { editingItem = item }
      Button("Remove from Wishlist", systemImage: "trash", role: .destructive) { remove(item) }
    }
    .swipeActions(edge: .leading) {
      Button("Edit", systemImage: "square.and.pencil") { editingItem = item }
        .tint(BrickColor.blue.fill)
      if !isOwned {
        Button("Got It", systemImage: "gift") { moveToCollection(item) }
          .tint(BrickColor.green.fill)
      }
    }
    .swipeActions(edge: .trailing) {
      Button("Remove", systemImage: "trash", role: .destructive) { remove(item) }
    }
  }

  // MARK: Prices

  /// Looks up prices that are missing or a week old, a few per visit, so
  /// the rows show them and the list can sort by price. Needs the Brickset
  /// key; without one the rows simply show no price.
  private func refreshPrices() async {
    guard let retailPrices, serviceSettings?.hasBricksetKey == true else { return }
    await WishlistPrices.refresh(
      items,
      region: RetailRegion(locale: .current),
      lookup: retailPrices,
      provider: (serviceSettings?.services ?? services).prices,
      context: modelContext
    )
  }

  /// Whether the set is still sold, from the last lookup, when that was in
  /// the entry's currency.
  private func retailStatus(of item: WishlistItem) -> RetailStatus? {
    guard item.retailPrice != nil,
          let info = retailPrices?.latestInfo(forSet: item.setNumber, region: RetailRegion(locale: .current)),
          info.currencyCode == item.currencyCode
    else { return nil }
    return info.status()
  }

  /// Saves a priority picked from the row's menu.
  private func priority(of item: WishlistItem) -> Binding<WishlistPriority> {
    Binding(
      get: { item.priority },
      set: { newValue in
        do {
          try Wishlist.update(item, priority: newValue, note: item.note, in: modelContext)
        } catch {
          // Already logged; the old priority is back.
        }
      }
    )
  }

  /// Set numbers in the collection (normalized), leaving out sets waiting
  /// to be deleted.
  private var ownedSetNumbers: Set<String> {
    Set(collection.leavingOutPendingDeletes(pendingDeletes).map { OwnedSetMatcher.normalized($0.setNumber) }.filter { !$0.isEmpty })
  }

  private func moveToCollection(_ item: WishlistItem) {
    gotIt = WishlistMove(item, existingThemes: SetDetailsDraft.themeChoices(from: collection.map(\.theme)))
  }

  private func remove(_ item: WishlistItem) {
    if editingItem == item { editingItem = nil }
    modelContext.removeFromWishlist(item, through: pendingDeletes)
  }

  /// Shares the whole wishlist (not just a search's results) as a text
  /// list of gift ideas, most wanted first. Left out while the list is empty.
  @ViewBuilder
  private func shareButton(_ items: [WishlistItem]) -> some View {
    let text = WishlistExporter.shareText(for: items, storeLinks: services.storeLinks)
    if !text.isEmpty {
      ShareLink(
        item: text,
        subject: Text(WishlistExporter.title),
        preview: SharePreview(WishlistExporter.title)
      )
      .accessibilityHint("Shares your wishlist as a list with a store link for each set")
      .help("Share your wishlist as a list with a store link for each set")
    }
  }

  private func sortMenu(hasPrices: Bool) -> some View {
    Menu("Sort", systemImage: "arrow.up.arrow.down") {
      Picker("Sort by", selection: $sortOrder) {
        ForEach(WishlistSortOrder.available(hasPrices: hasPrices)) { order in
          Text(order.title).tag(order)
        }
      }
      .pickerStyle(.inline)
    }
  }

  // MARK: Empty states

  @ViewBuilder
  private func emptyState(isEmpty: Bool, hasResults: Bool) -> some View {
    if isEmpty {
      ContentUnavailableView(
        "No Wishlist Sets Yet",
        systemImage: "star",
        description: Text("Add a set from its page in Find a Set. Your wishlist syncs with your other devices.")
      )
    } else if !hasResults {
      ContentUnavailableView.search(text: searchText)
    }
  }

  /// Opens the collection's copy of a set and closes the sheet, when the
  /// window can show it.
  private var openOwned: ((LegoSet) -> Void)? {
    guard let onOpenOwned else { return nil }
    return { set in
      onOpenOwned(set)
      dismiss()
    }
  }
}

#Preview(traits: .sampleData) {
  WishlistView()
}

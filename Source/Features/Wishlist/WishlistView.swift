import NextBagKit
import SwiftData
import SwiftUI

/// The sets the person wants, kept apart from the collection and synced
/// through iCloud. Grouped and sorted by `WishlistOrganizer`; a set opens
/// its catalog page, where it can be added to the collection. Shown as a
/// sheet with its own navigation stack and Done button.
struct WishlistView: View {
  /// Called with an owned set the user opens from a catalog page, after
  /// which the sheet closes. Nil leaves that button out.
  var onOpenOwned: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \WishlistItem.dateAdded) private var allItems: [WishlistItem]
  @AppStorage(SettingsKey.wishlistSortOrder) private var sortOrder: WishlistSortOrder = .priority
  @State private var searchText = ""
  /// The catalog pages pushed over the list.
  @State private var path: [CatalogSet] = []
  @State private var editingItem: WishlistItem?

  init(onOpenOwned: ((LegoSet) -> Void)? = nil) {
    self.onOpenOwned = onOpenOwned
  }

  /// The wishlist, leaving out a set waiting to be removed.
  private var items: [WishlistItem] { allItems.leavingOutPendingDeletes(pendingDeletes) }

  var body: some View {
    let items = items
    let sections = WishlistOrganizer.sections(
      for: WishlistOrganizer.search(items, query: searchText),
      order: sortOrder
    )
    NavigationStack(path: $path) {
      List {
        ForEach(sections) { section in
          Section {
            ForEach(section.items) { item in
              row(item)
            }
          } header: {
            SectionHeader(title: section.title, count: section.items.count, isTheme: sortOrder == .theme)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .overlay { emptyState(isEmpty: items.isEmpty, hasResults: !sections.isEmpty) }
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
          sortMenu(hasPrices: WishlistOrganizer.hasPrices(items))
        }
      }
    }
    .sheet(item: $editingItem) { item in
      WishlistItemEditor(item: item)
    }
    .undoToastInSheet()
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }

  // MARK: Rows

  /// A plain button, so a tap opens only this row.
  private func row(_ item: WishlistItem) -> some View {
    Button { path.append(item.catalogSet) } label: {
      WishlistRow(item: item)
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows the set's details")
    .listRowBackground(BrickPalette.tile)
    .contextMenu {
      WishlistPriorityPicker(selection: priority(of: item))
      Button("Edit Note…", systemImage: "square.and.pencil") { editingItem = item }
      Button("Remove from Wishlist", systemImage: "trash", role: .destructive) { remove(item) }
    }
    .swipeActions(edge: .leading) {
      Button("Edit", systemImage: "square.and.pencil") { editingItem = item }
        .tint(BrickColor.blue.fill)
    }
    .swipeActions(edge: .trailing) {
      Button("Remove", systemImage: "trash", role: .destructive) { remove(item) }
    }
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

  private func remove(_ item: WishlistItem) {
    if editingItem == item { editingItem = nil }
    modelContext.removeFromWishlist(item, through: pendingDeletes)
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

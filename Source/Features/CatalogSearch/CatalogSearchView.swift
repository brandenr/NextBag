import NextBagKit
import SwiftData
import SwiftUI

/// "Find a Set": look up any LEGO set in the catalog by name, number or
/// theme, owned or not, with the sets already in the collection marked.
/// A set the collection has opens its own page; any other opens its catalog
/// page (`CatalogSetView`). Shown as a sheet; it has its own navigation
/// stack and Done button.
struct CatalogSearchView: View {
  /// Called with an owned set the user opens, from the results or a catalog
  /// page, after which the sheet closes. Nil opens owned sets' catalog pages
  /// instead.
  var onSelect: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \LegoSet.name) private var allSets: [LegoSet]
  @Query(sort: \WishlistItem.dateAdded) private var allWishlist: [WishlistItem]
  @State private var model = CatalogSearchModel()
  /// The catalog pages pushed over the results.
  @State private var path: [CatalogSet] = []
  @FocusState private var isSearchFocused: Bool

  /// - Parameter initialText: Words to search for as the sheet opens, such
  ///   as those handed over by "Find a set in Next Bag".
  init(initialText: String = "", onSelect: ((LegoSet) -> Void)? = nil) {
    self.onSelect = onSelect
    let model = CatalogSearchModel()
    model.text = initialText.trimmingCharacters(in: .whitespacesAndNewlines)
    _model = State(initialValue: model)
  }

  /// The settings' services pick up a key added while the sheet is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }
  private var catalog: any SetCatalog { currentServices.catalog }
  private var hasKey: Bool { serviceSettings?.hasRebrickableKey ?? true }

  /// Sets in the collection, leaving out any waiting to be deleted.
  private var ownedSets: [LegoSet] { allSets.leavingOutPendingDeletes(pendingDeletes) }

  /// The wishlist, leaving out a set waiting to be removed.
  private var wishlist: [WishlistItem] { allWishlist.leavingOutPendingDeletes(pendingDeletes) }

  var body: some View {
    let ownedNumbers = Set(ownedSets.map(\.setNumber))
    NavigationStack(path: $path) {
      content
        .scrollContentBackground(.hidden)
        .background(BrickPalette.baseplate)
        .navigationTitle("Find a Set")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or set number")
        #else
        .searchable(text: $model.text, prompt: "Name or set number")
        #endif
        .searchFocused($isSearchFocused)
        .autocorrectionDisabled()
        .onSubmit(of: .search) { model.searchNow(in: catalog) }
        .onChange(of: model.text) { model.search(in: catalog) }
        .onChange(of: model.theme) { model.search(in: catalog, waiting: false) }
        .navigationDestination(for: CatalogSet.self) { catalogSet in
          CatalogSetView(catalogSet: catalogSet, onOpenOwned: openOwned)
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
          }
          ToolbarItem {
            themeMenu
          }
        }
    }
    // Rerun once a key is added or changed, so fixing a rejected key retries.
    .task(id: serviceSettings?.rebrickableKey) {
      // A search under the old key (or none) never finishes under the new one.
      model.cancel()
      guard hasKey else { return }
      isSearchFocused = true
      await model.loadThemes(from: catalog)
      // The sheet may have closed, or the key changed again, while themes loaded.
      guard !Task.isCancelled else { return }
      if !model.query.isEmpty {
        model.search(in: catalog, waiting: false)
      }
    }
    .onChange(of: ownedNumbers, initial: true) { _, numbers in model.setOwned(numbers) }
    .onDisappear { model.cancel() }
    .undoToastInSheet()
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }

  // MARK: Content

  @ViewBuilder
  private var content: some View {
    if !hasKey {
      Form { keySection }
        .formStyle(.grouped)
    } else if model.results.isEmpty {
      emptyState
    } else {
      List {
        Section {
          ForEach(model.results, id: \.setNumber) { result in
            row(result)
              .onAppear {
                if result.setNumber == model.results.last?.setNumber { model.loadMore(from: catalog) }
              }
          }
        } header: {
          Text("\(model.totalCount) sets found")
        } footer: {
          listFooter
        }
      }
    }
  }

  private var keySection: some View {
    Section {
      Text("Add your Rebrickable key in Settings to look up any LEGO set.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
    }
  }

  @ViewBuilder
  private var emptyState: some View {
    switch model.phase {
    case .idle:
      ContentUnavailableView(
        "Look Up Any Set",
        systemImage: "magnifyingglass",
        description: Text("Search by name or set number, or pick a theme to browse. Sets you own are marked.")
      )
    case .searching:
      VStack(spacing: 14) {
        BrickBuildingIndicator()
        Text("Searching the catalog…")
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .finished:
      if let message = model.message {
        ContentUnavailableView {
          Label("Search Didn't Work", systemImage: "exclamationmark.magnifyingglass")
        } description: {
          Text(message)
        } actions: {
          if model.needsCatalogKey {
            // A key is saved but Rebrickable turned it down.
            NavigationLink("Check Rebrickable Key") { ServiceKeyForm(.rebrickable) }
          }
        }
      } else if model.canLoadMore {
        // Pages so far held no new sets, but more remain.
        ContentUnavailableView {
          Label("Still Looking", systemImage: "magnifyingglass")
        } description: {
          Text("The first pages had no sets to show. Load the next ones to keep looking.")
        } actions: {
          loadMoreButton
        }
      } else {
        ContentUnavailableView.search(text: model.text)
      }
    }
  }

  @ViewBuilder
  private var listFooter: some View {
    if model.isLoadingMore {
      HStack {
        Spacer()
        BrickBuildingIndicator()
        Spacer()
      }
      .padding(.vertical, 8)
    } else {
      VStack(alignment: .leading, spacing: 8) {
        if let message = model.message {
          Text(message)
        }
        // Scrolling loads more by itself; the button covers a page that
        // failed or added no new rows to scroll to.
        if model.canLoadMore {
          loadMoreButton
        }
      }
    }
  }

  private var loadMoreButton: some View {
    Button("Load More") { model.loadMore(from: catalog) }
  }

  private var themeMenu: some View {
    Menu {
      Picker("Theme", selection: $model.theme) {
        Text("All Themes").tag(CatalogTheme?.none)
        ForEach(model.themes) { theme in
          Text(theme.name).tag(Optional(theme))
        }
      }
      .pickerStyle(.inline)
    } label: {
      Label(model.theme?.name ?? String(localized: "All Themes"), systemImage: "line.3.horizontal.decrease.circle")
    }
    .disabled(!hasKey || model.themes.isEmpty)
  }

  // MARK: Rows

  /// Plain buttons, so a tap opens only this row.
  private func row(_ result: CatalogSet) -> some View {
    rowButton(result)
      .contextMenu { wishlistMenuItem(result) }
  }

  @ViewBuilder
  private func rowButton(_ result: CatalogSet) -> some View {
    let owned = model.isOwned(result)
    if owned, let openOwned, let set = ownedSet(matching: result) {
      Button { openOwned(set) } label: {
        CatalogSetRow(set: result, isOwned: true, showsChevron: true)
      }
      .buttonStyle(.plain)
      .accessibilityHint("Opens your set")
    } else {
      Button { path.append(result) } label: {
        CatalogSetRow(set: result, isOwned: owned, showsChevron: true)
      }
      .buttonStyle(.plain)
      .accessibilityHint("Shows the set's details")
    }
  }

  /// Adds the set to the wishlist, or says it's there already.
  @ViewBuilder
  private func wishlistMenuItem(_ result: CatalogSet) -> some View {
    if Wishlist.entry(for: result.setNumber, in: wishlist) != nil {
      Button("On Your Wishlist", systemImage: "star.fill") {}
        .disabled(true)
    } else {
      Button("Add to Wishlist", systemImage: "star") {
        WishlistAdder(context: modelContext, services: currentServices, pendingDeletes: pendingDeletes)
          .add(result, wishlist: allWishlist)
      }
    }
  }

  /// Opens the collection's copy of a set and closes the sheet, when the
  /// window can show it.
  private var openOwned: ((LegoSet) -> Void)? {
    guard let onSelect else { return nil }
    return { set in
      onSelect(set)
      dismiss()
    }
  }

  /// The collection's copy of a catalog set. Looked up only for owned rows.
  private func ownedSet(matching result: CatalogSet) -> LegoSet? {
    OwnedSetMatcher.firstMatch(for: result.setNumber, in: ownedSets, number: { $0.setNumber })
  }
}

#Preview(traits: .sampleData) {
  CatalogSearchView()
}

import NextBagKit
import SwiftData
import SwiftUI

/// "Find a Set": look up any LEGO set in the catalog by name, number or
/// theme, owned or not, with the sets already in the collection marked.
/// Shown as a sheet; it has its own navigation stack and Done button.
struct CatalogSearchView: View {
  /// Called with an owned set the user picks from the results, after which
  /// the sheet closes. Nil shows the results without making them tappable.
  var onSelect: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \LegoSet.name) private var allSets: [LegoSet]
  @State private var model = CatalogSearchModel()
  @FocusState private var isSearchFocused: Bool

  init(onSelect: ((LegoSet) -> Void)? = nil) {
    self.onSelect = onSelect
  }

  /// The settings' services pick up a key added while the sheet is open.
  private var catalog: any SetCatalog { (serviceSettings?.services ?? services).catalog }
  private var hasKey: Bool { serviceSettings?.hasRebrickableKey ?? true }

  /// Sets in the collection, leaving out any waiting to be deleted.
  private var ownedSets: [LegoSet] {
    allSets.filter { pendingDeletes?.isHidden($0.persistentModelID) != true }
  }

  var body: some View {
    let ownedNumbers = Set(ownedSets.map(\.setNumber))
    NavigationStack {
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
      guard hasKey else { return }
      isSearchFocused = true
      await model.loadThemes(from: catalog)
      if !model.query.isEmpty, model.phase != .searching {
        model.search(in: catalog, waiting: false)
      }
    }
    .onChange(of: ownedNumbers, initial: true) { _, numbers in model.setOwned(numbers) }
    .onDisappear { model.cancel() }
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
    } else if let message = model.message {
      // A later page didn't load; scrolling back down tries again.
      Text(message)
    }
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

  @ViewBuilder
  private func row(_ result: CatalogSet) -> some View {
    let owned = model.isOwned(result)
    if owned, let onSelect, let set = ownedSet(matching: result) {
      // Plain style, so a tap picks only this row.
      Button {
        onSelect(set)
        dismiss()
      } label: {
        CatalogSetRow(set: result, isOwned: true, showsChevron: true)
      }
      .buttonStyle(.plain)
      .accessibilityHint("Opens your set")
    } else {
      CatalogSetRow(set: result, isOwned: owned, showsChevron: false)
    }
  }

  /// The collection's copy of a catalog set. Looked up only for owned rows.
  private func ownedSet(matching result: CatalogSet) -> LegoSet? {
    let number = OwnedSetMatcher.normalized(result.setNumber)
    return ownedSets.first { OwnedSetMatcher.normalized($0.setNumber) == number }
  }
}

#Preview(traits: .sampleData) {
  CatalogSearchView()
}

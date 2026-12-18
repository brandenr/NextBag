import NextBagKit
import SwiftUI

/// What the set list asks its window to do.
struct SetListActions {
  var addSet: @MainActor () -> Void
  var edit: @MainActor (LegoSet) -> Void
  /// Asks before deleting.
  var confirmDeleting: @MainActor ([LegoSet]) -> Void
  var findPiece: @MainActor () -> Void
  /// Looks up any set in the catalog, owned or not.
  var findSet: @MainActor () -> Void
  var importSets: @MainActor () -> Void
  /// The sets the person wants, kept apart from the collection.
  var showWishlist: @MainActor () -> Void
  /// iOS and iPadOS only; a Mac opens its Settings window instead.
  var showSettings: @MainActor () -> Void
}

/// The collection list: the brick-stack header, a section per group, the
/// empty and searching states, and the sort, filter and add toolbar.
struct SetListView: View {
  let collection: CollectionSnapshot<LegoSet>
  /// Outside a split view's sidebar, iPhone lists don't select rows on
  /// tap, so the book layout's rows are buttons.
  let selectsOnTap: Bool
  @Binding var selection: LegoSet?
  @Binding var searchText: String
  @Binding var sortOrder: SetSortOrder
  @Binding var kindFilter: SetKindFilter
  /// Sets on the wishlist, shown on its row.
  let wishlistCount: Int
  let syncStatus: SyncActivity.Status?
  let actions: SetListActions

  var body: some View {
    List(selection: $selection) {
      // Mounted even when empty, so the first set added still drops in.
      if searchText.isEmpty {
        Section {
          CollectionHeader(setCount: collection.all.count, counts: collection.counts, syncSummary: syncStatus?.summary) { kindFilter = $0 }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        Section {
          WishlistListRow(count: wishlistCount, action: actions.showWishlist)
            .listRowBackground(BrickPalette.tile)
        }
      }
      ForEach(collection.sections) { section in
        Section {
          ForEach(section.items) { set in
            row(set)
          }
          .onDelete { offsets in
            actions.confirmDeleting(offsets.map { section.items[$0] })
          }
        } header: {
          SectionHeader(title: section.title, count: section.items.count, isTheme: sortOrder == .theme)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .overlay { emptyState }
    #if os(macOS)
    .onDeleteCommand {
      if let selection { actions.confirmDeleting([selection]) }
    }
    #endif
    .searchable(text: $searchText, prompt: "Name, number, theme or bin")
    .navigationTitle(kindFilter == .all ? String(localized: "My Sets") : kindFilter.title)
    .toolbar {
      CollectionToolbar(collection: collection, sortOrder: $sortOrder, kindFilter: $kindFilter, actions: actions)
    }
  }

  private func row(_ set: LegoSet) -> some View {
    // No tap gesture on a selectable row: even a simultaneous one
    // cancels the list's own touch, so the row never gets selected.
    Group {
      if selectsOnTap {
        Button { selection = set } label: { SetRow(set: set).contentShape(.rect) }
          .buttonStyle(.plain)
      } else {
        SetRow(set: set)
      }
    }
    .tag(set)
    .listRowBackground(BrickPalette.tile)
    .contextMenu {
      Button("Edit Details", systemImage: "pencil") { actions.edit(set) }
      SpillBricksButton(source: SpillSource(set))
      Button("Delete Set…", systemImage: "trash", role: .destructive) { actions.confirmDeleting([set]) }
    }
    .swipeActions(edge: .leading) {
      Button("Edit", systemImage: "pencil") { actions.edit(set) }
        .tint(BrickColor.blue.fill)
    }
    // Custom swipe actions turn off the one .onDelete would add, so it's spelled out.
    .swipeActions(edge: .trailing) {
      Button("Delete", systemImage: "trash", role: .destructive) { actions.confirmDeleting([set]) }
    }
  }

  @ViewBuilder
  private var emptyState: some View {
    if collection.isEmpty, syncStatus?.isFirstSyncRunning == true {
      // A new device: the sets are on their way from iCloud.
      ContentUnavailableView {
        Label("Syncing Your Sets", systemImage: "icloud.and.arrow.down")
      } description: {
        Text("Your sets are coming from iCloud. They'll appear here as they arrive.")
      } actions: {
        BrickBuildingIndicator()
      }
    } else if collection.isEmpty {
      ContentUnavailableView {
        Label("No Sets Yet", systemImage: "square.stack.3d.up")
      } description: {
        Text("Add a set to start tracking its rebuild.")
      } actions: {
        Button("Add Set", systemImage: "plus") { actions.addSet() }
          .buttonStyle(.brick)
      }
    } else if collection.sections.isEmpty {
      if searchText.isEmpty {
        ContentUnavailableView {
          Label("No \(kindFilter.title)", systemImage: "line.3.horizontal.decrease.circle")
        } description: {
          Text("Change a set's kind in Edit Details.")
        } actions: {
          Button("Show All Sets") { kindFilter = .all }
            .buttonStyle(.brick)
        }
      } else {
        ContentUnavailableView.search(text: searchText)
      }
    }
  }
}

/// The list's toolbar: sort and filter, add, more, and settings.
private struct CollectionToolbar: ToolbarContent {
  let collection: CollectionSnapshot<LegoSet>
  @Binding var sortOrder: SetSortOrder
  @Binding var kindFilter: SetKindFilter
  let actions: SetListActions

  var body: some ToolbarContent {
    ToolbarItem {
      Menu("Sort and Filter", systemImage: "arrow.up.arrow.down") {
        Section("Sort by") {
          Picker("Sort by", selection: $sortOrder) {
            ForEach(SetSortOrder.allCases) { order in
              Text(order.title).tag(order)
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        }
        Section("Show") {
          Picker("Show", selection: $kindFilter) {
            ForEach(SetKindFilter.allCases) { filter in
              Text("\(filter.title) (\(collection.count(for: filter)))").tag(filter)
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        }
      }
    }
    ToolbarItem(placement: .primaryAction) {
      Button("Add Set", systemImage: "plus") { actions.addSet() }
    }
    ToolbarItem {
      Menu("More", systemImage: "ellipsis.circle") {
        Button("Find a Set", systemImage: "magnifyingglass") { actions.findSet() }
        Button("Wishlist", systemImage: "star") { actions.showWishlist() }
        Button("Find a Piece's Set", systemImage: "puzzlepiece") { actions.findPiece() }
        Button("Import Sets…", systemImage: "square.and.arrow.down") { actions.importSets() }
      }
    }
    ToolbarItem {
      #if os(macOS)
      SettingsLink {
        Label("Settings", systemImage: "gearshape")
      }
      #else
      Button("Settings", systemImage: "gearshape") { actions.showSettings() }
      #endif
    }
  }
}

/// The list's way into the wishlist, with how many sets it holds. A plain
/// button with no tag, so the list never selects it.
private struct WishlistListRow: View {
  let count: Int
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Label("Wishlist", systemImage: "star.fill")
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
        Spacer(minLength: 0)
        Text("\(count) sets")
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(BrickPalette.inkSecondary)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(BrickPalette.inkSecondary)
          .accessibilityHidden(true)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows the sets you want")
  }
}

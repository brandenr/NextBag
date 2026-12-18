import NextBagKit
import SwiftData
import SwiftUI

struct ContentView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @Environment(SyncMonitor.self) private var syncMonitor: SyncMonitor?
  /// Every set, including any waiting out its Undo window.
  @Query private var allSets: [LegoSet]
  /// Every wishlist set, for the list's count.
  @Query private var wishlist: [WishlistItem]
  @AppStorage(SettingsKey.setSortOrder) private var sortOrder: SetSortOrder = .theme
  @AppStorage(SettingsKey.setKindFilter) private var kindFilter: SetKindFilter = .all
  @State private var selection: LegoSet?
  /// The set the one-set postures (tented, tabletop) show. Kept apart from
  /// `selection` so a posture change never opens a set in the list, and
  /// cleared when the list's selection changes so a new pick wins.
  @State private var oneSetFocus: LegoSet?
  @State private var searchText = ""
  @State private var isAddingSet = false
  /// The set whose details sheet is open from the list.
  @State private var editingSet: LegoSet?
  @State private var isShowingSettings = false
  @State private var isImportingSets = false
  @State private var isFindingPiece = false
  @State private var isFindingSet = false
  @State private var isShowingWishlist = false
  /// A set added or picked in a sheet, opened once that sheet has closed
  /// (and, for a new set, its brick has landed); dropped if the user picks
  /// or deletes something first.
  @State private var sheetPick = SheetPick<LegoSet>()
  /// Sets the user asked to delete, waiting on the confirmation.
  @State private var setsToConfirmDeleting: [LegoSet] = []
  /// Kept apart from `setsToConfirmDeleting`, which empties as the dialog
  /// closes, so the title doesn't change while it animates away.
  @State private var deleteConfirmationTitle = ""
  @State private var pendingDeletes = PendingDeletes()

  /// The sets to show: all of them but any waiting out the Undo window.
  private var sets: [LegoSet] {
    allSets.filter { !pendingDeletes.isHidden($0.persistentModelID) }
  }

  private var syncStatus: SyncActivity.Status? { syncMonitor?.status }

  /// The list's sets filtered, searched, sorted and counted once per redraw.
  private var collection: CollectionSnapshot<LegoSet> {
    CollectionSnapshot(sets, filter: kindFilter, query: searchText, order: sortOrder)
  }

  /// Sets in progress order, rebuilds under way first.
  private var setsByProgress: [LegoSet] {
    SetOrganizer.sections(for: sets, order: .progress).flatMap(\.items)
  }

  /// What the one-set postures (tented, tabletop) show: the set they
  /// pinned, else the selected set, else the first rebuild under way.
  private var focusedSet: LegoSet? {
    SetOrganizer.focus(preferring: oneSetFocus, selection, in: setsByProgress)
  }

  var body: some View {
    let collection = collection
    return DuoPostureReader { context in
      switch context.posture {
      case .tented:
        // Standing on the table: a hands-free view of one rebuild.
        TentedSetView(set: focusedSet)
          .onAppear(perform: pinFocusedSet)
          // Re-pin if the pinned set goes away (deleted here or by sync).
          .onChange(of: focusedSet, pinFocusedSet)
      case .tabletop:
        if let focusedSet, context.panes.secondary != nil {
          TabletopSetView(set: focusedSet, context: context, choices: setsByProgress, selection: $oneSetFocus)
            .onAppear(perform: pinFocusedSet)
            .onChange(of: focusedSet, pinFocusedSet)
        } else {
          clearOfHinge(context, collection)
        }
      case .book:
        if context.panes.secondary != nil {
          // One page each side of the fold: the list left, the set right.
          DuoSplitView(context: context) {
            NavigationStack { setList(collection, selectsOnTap: true) }
          } secondary: {
            NavigationStack { detail(collection) }
          }
        } else {
          clearOfHinge(context, collection)
        }
      case .standard, .cover, .flat:
        splitView(collection)
      }
    }
    .sheet(isPresented: $isAddingSet, onDismiss: openSheetPick) {
      SetEditorView(mode: .add) { newSet in
        // Opening it at once would cover the collection stack on iPhone
        // before the new set's brick lands on it.
        sheetPick.pick(newSet, after: reduceMotion ? .zero : .milliseconds(800))
      }
    }
    .sheet(item: $editingSet) { set in
      SetEditorView(mode: .edit(set))
    }
    .sheet(isPresented: $isImportingSets) {
      ImportSetsView()
    }
    .sheet(isPresented: $isFindingPiece, onDismiss: openSheetPick) {
      PieceFinderView { set in sheetPick.pick(set) }
    }
    .sheet(isPresented: $isFindingSet, onDismiss: openSheetPick) {
      CatalogSearchView { set in sheetPick.pick(set) }
    }
    .sheet(isPresented: $isShowingWishlist, onDismiss: openSheetPick) {
      WishlistView { set in sheetPick.pick(set) }
    }
    #if !os(macOS)
    .sheet(isPresented: $isShowingSettings) {
      SettingsView()
    }
    #endif
    .confirmationDialog(
      deleteConfirmationTitle,
      isPresented: isConfirmingDelete,
      titleVisibility: .visible,
      presenting: setsToConfirmDeleting
    ) { doomed in
      Button(SetDeletionWording.buttonTitle(count: doomed.count), role: .destructive) {
        delete(doomed)
      }
    } message: { doomed in
      Text(SetDeletionWording.confirmationMessage(
        setCount: doomed.count,
        photoCount: doomed.reduce(0) { $0 + ($1.photos?.count ?? 0) }
      ))
    }
    .undoToast(for: pendingDeletes, reduceMotion: reduceMotion)
    .focusedSceneValue(\.collectionActions, CollectionActions(addSet: { isAddingSet = true }))
    .onChange(of: selection) {
      oneSetFocus = nil
      // A newer choice (a tap, Siri, Spotlight) wins over a set a sheet is
      // still waiting to open.
      sheetPick.cancel()
    }
    .opensRequestedSets(from: sets, selection: $selection)
    .onChange(of: scenePhase) { _, phase in
      // Don't leave a delete hanging while the app is away.
      if phase != .active { pendingDeletes.commitNow() }
    }
    // Last, so every sheet above (including the ones Siri and Visual
    // Intelligence open) hides and undoes deletes through it.
    .environment(pendingDeletes)
  }

  /// Pins the set a one-set posture opened on: the one already pinned
  /// (kept between tented and tabletop), else the list's selection.
  /// Otherwise placing its last brick moves it down the progress order and
  /// the screen would switch to a different set mid-tap.
  ///
  /// Pins to `oneSetFocus`, never `selection`: on iPhone a selection pushes
  /// the set's page, so pinning there opened a set the user never picked
  /// once the phone left the posture.
  private func pinFocusedSet() {
    oneSetFocus = focusedSet
  }

  /// The usual layout, kept to one side of a hinge too close to an edge
  /// for two panes.
  private func clearOfHinge(_ context: DuoLayoutContext, _ collection: CollectionSnapshot<LegoSet>) -> some View {
    DuoSplitView(context: context) {
      splitView(collection)
    } secondary: {
      EmptyView()
    }
  }

  private func splitView(_ collection: CollectionSnapshot<LegoSet>) -> some View {
    NavigationSplitView {
      setList(collection, selectsOnTap: false)
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 260, ideal: 320)
        #endif
    } detail: {
      detail(collection)
    }
  }

  private func setList(_ collection: CollectionSnapshot<LegoSet>, selectsOnTap: Bool) -> some View {
    SetListView(
      collection: collection,
      selectsOnTap: selectsOnTap,
      selection: $selection,
      searchText: $searchText,
      sortOrder: $sortOrder,
      kindFilter: $kindFilter,
      wishlistCount: wishlist.leavingOutPendingDeletes(pendingDeletes).count,
      syncStatus: syncStatus,
      actions: listActions
    )
  }

  private var listActions: SetListActions {
    SetListActions(
      addSet: { isAddingSet = true },
      edit: { editingSet = $0 },
      confirmDeleting: confirmDeleting,
      findPiece: { isFindingPiece = true },
      findSet: { isFindingSet = true },
      importSets: { isImportingSets = true },
      showWishlist: { isShowingWishlist = true },
      showSettings: { isShowingSettings = true }
    )
  }

  @ViewBuilder
  private func detail(_ collection: CollectionSnapshot<LegoSet>) -> some View {
    if let selection {
      SetDetailView(set: selection)
    } else if !collection.sections.isEmpty {
      // With room beside the list (iPad, Mac, Duo book), the collection as
      // cards with pictures, in the list's order, until a set is picked.
      SetGridView(sets: collection.orderedItems) { selection = $0 }
    } else {
      ContentUnavailableView("Select a Set", systemImage: "shippingbox", description: Text("Pick a set to update its rebuild progress and photos."))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BrickPalette.baseplate)
    }
  }

  /// Opens the set a sheet added or picked, now that the sheet has closed.
  /// A set chosen meanwhile cancels the pick (see `onChange(of: selection)`).
  private func openSheetPick() {
    sheetPick.sheetClosed { set in
      guard !set.isDeleted else { return }
      selection = set
    }
  }

  private var isConfirmingDelete: Binding<Bool> {
    Binding(
      get: { !setsToConfirmDeleting.isEmpty },
      set: { if !$0 { setsToConfirmDeleting = [] } }
    )
  }

  private func confirmDeleting(_ doomed: [LegoSet]) {
    guard !doomed.isEmpty else { return }
    deleteConfirmationTitle = SetDeletionWording.confirmationTitle(count: doomed.count, name: doomed.first?.name ?? "")
    setsToConfirmDeleting = doomed
  }

  /// Hides the sets with Undo offered for a few seconds, then deletes them.
  private func delete(_ doomed: [LegoSet]) {
    setsToConfirmDeleting = []
    sheetPick.cancel()
    if let editingSet, doomed.contains(editingSet) { self.editingSet = nil }
    if let selection, doomed.contains(selection) { self.selection = nil }
    if let oneSetFocus, doomed.contains(oneSetFocus) { self.oneSetFocus = nil }
    modelContext.deleteWithUndo(
      doomed,
      message: SetDeletionWording.undoMessage(count: doomed.count, name: doomed.first?.name ?? ""),
      describing: "sets",
      through: pendingDeletes
    )
  }
}

#Preview("Standard", traits: .sampleData) {
  ContentView()
}

#Preview("Duo tented", traits: .sampleData) {
  ContentView()
    .environment(\.duoPostureOverride, .tented)
}

#Preview("Duo book", traits: .sampleData) {
  ContentView()
    .environment(\.duoPostureOverride, .book(hinge: CGRect(x: 190, y: 0, width: 20, height: 2000)))
}

#Preview("Duo tabletop", traits: .sampleData) {
  ContentView()
    .environment(\.duoPostureOverride, .tabletop(hinge: CGRect(x: 0, y: 380, width: 2000, height: 20)))
}

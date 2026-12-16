import SwiftData
import SwiftUI

struct ContentView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @Environment(SyncMonitor.self) private var syncMonitor: SyncMonitor?
  /// Every set, including any waiting out its Undo window.
  @Query private var allSets: [LegoSet]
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
  /// Opens a just-added set after its brick lands; cancelled if the user
  /// picks or deletes something first.
  @State private var pendingSelection: Task<Void, Never>?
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
    .sheet(isPresented: $isAddingSet) {
      SetEditorView(mode: .add) { newSet in select(added: newSet) }
    }
    .sheet(item: $editingSet) { set in
      SetEditorView(mode: .edit(set))
    }
    .sheet(isPresented: $isImportingSets) {
      ImportSetsView()
    }
    .sheet(isPresented: $isFindingPiece) {
      PieceFinderView { set in selection = set }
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
      Button(doomed.count == 1 ? "Delete Set" : "Delete \(doomed.count) Sets", role: .destructive) {
        delete(doomed)
      }
    } message: { doomed in
      Text(deleteConfirmationMessage(doomed))
    }
    .undoToast(for: pendingDeletes, reduceMotion: reduceMotion)
    .environment(pendingDeletes)
    .focusedSceneValue(\.collectionActions, CollectionActions(addSet: { isAddingSet = true }))
    .onChange(of: selection) { oneSetFocus = nil }
    .onChange(of: scenePhase) { _, phase in
      // Don't leave a delete hanging while the app is away.
      if phase != .active { pendingDeletes.commitNow() }
    }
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

  /// - Parameter selectsOnTap: Outside a split view's sidebar, iPhone lists
  ///   don't select rows on tap, so the book layout's rows are buttons.
  private func setList(_ collection: CollectionSnapshot<LegoSet>, selectsOnTap: Bool) -> some View {
    List(selection: $selection) {
      // Mounted even when empty, so the first set added still drops in.
      if searchText.isEmpty {
        Section {
          CollectionHeader(setCount: collection.all.count, counts: collection.counts, syncSummary: syncStatus?.summary) { kindFilter = $0 }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
      }
      ForEach(collection.sections) { section in
        Section {
          ForEach(section.items) { set in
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
              Button("Edit Details", systemImage: "pencil") { editingSet = set }
              SpillBricksButton(source: SpillSource(set))
              Button("Delete Set…", systemImage: "trash", role: .destructive) { confirmDeleting([set]) }
            }
            .swipeActions(edge: .leading) {
              Button("Edit", systemImage: "pencil") { editingSet = set }
                .tint(BrickColor.blue.fill)
            }
            // Custom swipe actions turn off the one .onDelete would add, so it's spelled out.
            .swipeActions(edge: .trailing) {
              Button("Delete", systemImage: "trash", role: .destructive) { confirmDeleting([set]) }
            }
          }
          .onDelete { offsets in
            confirmDeleting(offsets.map { section.items[$0] })
          }
        } header: {
          SectionHeader(title: section.title, count: section.items.count, isTheme: sortOrder == .theme)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .overlay {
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
          Button("Add Set", systemImage: "plus") { isAddingSet = true }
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
    #if os(macOS)
    .onDeleteCommand {
      if let selection { confirmDeleting([selection]) }
    }
    #endif
    .searchable(text: $searchText, prompt: "Name, number, theme or bin")
    .navigationTitle(kindFilter == .all ? "My Sets" : kindFilter.title)
    .toolbar {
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
        Button("Add Set", systemImage: "plus") { isAddingSet = true }
      }
      ToolbarItem {
        Menu("More", systemImage: "ellipsis.circle") {
          Button("Find a Piece's Set", systemImage: "puzzlepiece") { isFindingPiece = true }
          Button("Import Sets…", systemImage: "square.and.arrow.down") { isImportingSets = true }
        }
      }
      ToolbarItem {
        #if os(macOS)
        SettingsLink {
          Label("Settings", systemImage: "gearshape")
        }
        #else
        Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
        #endif
      }
    }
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

  /// Opens a set that was just added once its brick has landed on the
  /// collection stack. Opening it at once would cover the stack on iPhone.
  private func select(added newSet: LegoSet) {
    let selectionBefore = selection
    pendingSelection?.cancel()
    pendingSelection = Task {
      if !reduceMotion { try? await Task.sleep(for: .milliseconds(800)) }
      // Leave it alone if a set was picked or the new one deleted meanwhile.
      guard !Task.isCancelled, !newSet.isDeleted, selection == selectionBefore else { return }
      selection = newSet
    }
  }

  private var isConfirmingDelete: Binding<Bool> {
    Binding(
      get: { !setsToConfirmDeleting.isEmpty },
      set: { if !$0 { setsToConfirmDeleting = [] } }
    )
  }

  private static func confirmationTitle(for doomed: [LegoSet]) -> String {
    if doomed.count == 1, let set = doomed.first {
      return set.name.isEmpty ? "Delete this set?" : "Delete \u{201C}\(set.name)\u{201D}?"
    }
    return "Delete \(doomed.count) sets?"
  }

  private func deleteConfirmationMessage(_ doomed: [LegoSet]) -> String {
    let photos = doomed.reduce(0) { $0 + ($1.photos?.count ?? 0) }
    let photoNote = switch photos {
    case 0: ""
    case 1: doomed.count == 1 ? " Its photo goes too." : " Their 1 photo goes too."
    default: doomed.count == 1 ? " Its \(photos) photos go too." : " Their \(photos) photos go too."
    }
    let them = doomed.count == 1 ? "it" : "them"
    return "This removes \(them) from all your devices.\(photoNote)"
  }

  private func confirmDeleting(_ doomed: [LegoSet]) {
    guard !doomed.isEmpty else { return }
    deleteConfirmationTitle = Self.confirmationTitle(for: doomed)
    setsToConfirmDeleting = doomed
  }

  /// Hides the sets with Undo offered for a few seconds, then deletes them.
  private func delete(_ doomed: [LegoSet]) {
    setsToConfirmDeleting = []
    pendingSelection?.cancel()
    if let editingSet, doomed.contains(editingSet) { self.editingSet = nil }
    if let selection, doomed.contains(selection) { self.selection = nil }
    if let oneSetFocus, doomed.contains(oneSetFocus) { self.oneSetFocus = nil }
    let message = doomed.count == 1 && !doomed[0].name.isEmpty ? "\(doomed[0].name) deleted" : "\(doomed.count) sets deleted"
    let context = modelContext
    pendingDeletes.schedule(message, hiding: Set(doomed.map(\.persistentModelID))) {
      context.deleteAndSave(doomed, describing: "sets")
    }
  }
}

/// The collection as a stack of bricks with its totals. Adding a set drops
/// a brick on top.
private struct CollectionHeader: View {
  let setCount: Int
  let counts: CollectionCounts
  /// How iCloud sync stands, when there's something to say.
  let syncSummary: String?
  /// Tapping a count shows just those sets.
  var onFilter: (SetKindFilter) -> Void


  var body: some View {
    HStack(alignment: .bottom, spacing: 16) {
      BrickStackView(count: setCount, maximumVisible: 4, dropDistance: 90, brickWidth: 64)
      VStack(alignment: .leading, spacing: 4) {
        filterButton(.all, hint: "Shows all sets") {
          Text(setCount == 1 ? "1 set" : "\(setCount) sets")
            .font(.brick(.title2))
            .foregroundStyle(BrickPalette.ink)
        }
        filterButton(.project, hint: "Shows only Project Sets") {
          Text(counts.rebuildSummary)
            .font(.brick(.subheadline, weight: .semibold))
            .foregroundStyle(BrickPalette.inkSecondary)
        }
        if let newBuildSummary = counts.newBuildSummary {
          filterButton(.newBuild, hint: "Shows only New Builds") {
            Text(newBuildSummary)
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.inkSecondary)
          }
        }
        if let builtSummary = counts.builtSummary {
          filterButton(.built, hint: "Shows only Built Sets") {
            Text(builtSummary)
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.inkSecondary)
          }
        }
        if let syncSummary {
          Label(syncSummary, systemImage: "icloud")
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
    }
    .padding(.vertical, 6)
  }

  /// Plain style, so each count takes only its own taps: buttons sharing
  /// a list row with the default style all fire together.
  private func filterButton<Label: View>(_ filter: SetKindFilter, hint: String, @ViewBuilder label: () -> Label) -> some View {
    Button { onFilter(filter) } label: { label() }
      .buttonStyle(.plain)
      .accessibilityHint(hint)
  }
}

private struct SectionHeader: View {
  let title: String
  let count: Int
  /// Theme sections get the theme's brick, so the color matches the rows.
  let isTheme: Bool

  var body: some View {
    HStack(spacing: 8) {
      if isTheme {
        BrickTag(theme: title)
      } else {
        Text(title)
          .font(.brick(.subheadline))
          .foregroundStyle(BrickPalette.ink)
      }
      Text("\(count)")
        .font(.brick(.subheadline, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(BrickPalette.inkSecondary)
    }
    .textCase(nil)
    .accessibilityElement(children: .combine)
  }
}

private struct SetRow: View {
  let set: LegoSet
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    // At accessibility text sizes the picture goes above, leaving the name the full width.
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    layout {
      SetThumbnail(set: set)
      details
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
    // For the UI tests, which find a row by its set's name.
    .accessibilityIdentifier("SetRow-\(set.name)")
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(set.name)
          .font(.brick(.headline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
        Spacer()
        if SetOrganizer.stage(of: set) == .complete {
          Image(systemName: "checkmark.seal.fill")
            .foregroundStyle(BrickColor.green.fill)
            .accessibilityLabel("Rebuilt")
        }
      }
      if !set.kind.tracksProgress {
        BrickTag(set.kind.statusTitle, color: .charcoal)
      } else {
        BrickProgressBar(progress: set.buildProgress, color: .forTheme(set.theme), slots: SetProgressPanel.slots)
      }
      Text(set.setNumber.isEmpty ? "Set number unknown" : "#\(set.setNumber)")
        .font(.caption)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }
}

#Preview("Standard") {
  ContentView()
    .modelContainer(PreviewSampleData.container())
}

#Preview("Duo tented") {
  ContentView()
    .environment(\.duoPostureOverride, .tented)
    .modelContainer(PreviewSampleData.container())
}

#Preview("Duo book") {
  ContentView()
    .environment(\.duoPostureOverride, .book(hinge: CGRect(x: 190, y: 0, width: 20, height: 2000)))
    .modelContainer(PreviewSampleData.container())
}

#Preview("Duo tabletop") {
  ContentView()
    .environment(\.duoPostureOverride, .tabletop(hinge: CGRect(x: 0, y: 380, width: 2000, height: 20)))
    .modelContainer(PreviewSampleData.container())
}

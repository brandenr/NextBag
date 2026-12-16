import SwiftData
import SwiftUI

struct ContentView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Query private var sets: [LegoSet]
  @AppStorage("setSortOrder") private var sortOrder: SetSortOrder = .theme
  @AppStorage("setKindFilter") private var kindFilter: SetKindFilter = .all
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
  /// Opens a just-added set after its brick lands; cancelled if the user
  /// picks or deletes something first.
  @State private var pendingSelection: Task<Void, Never>?

  private var sections: [SetSection<LegoSet>] {
    SetOrganizer.sections(
      for: SetOrganizer.filter(sets, by: kindFilter).filter { SetOrganizer.matches($0, query: searchText) },
      order: sortOrder
    )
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
    DuoPostureReader { context in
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
          clearOfHinge(context)
        }
      case .book:
        if context.panes.secondary != nil {
          // One page each side of the fold: the list left, the set right.
          DuoSplitView(context: context) {
            NavigationStack { setList(selectsOnTap: true) }
          } secondary: {
            NavigationStack { detail }
          }
        } else {
          clearOfHinge(context)
        }
      case .standard, .cover, .flat:
        splitView
      }
    }
    .sheet(isPresented: $isAddingSet) {
      SetEditorView(mode: .add) { newSet in select(added: newSet) }
    }
    .sheet(item: $editingSet) { set in
      SetEditorView(mode: .edit(set))
    }
    .sheet(isPresented: $isShowingSettings) {
      SettingsView()
    }
    .onChange(of: selection) { oneSetFocus = nil }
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
  private func clearOfHinge(_ context: DuoLayoutContext) -> some View {
    DuoSplitView(context: context) {
      splitView
    } secondary: {
      EmptyView()
    }
  }

  private var splitView: some View {
    NavigationSplitView {
      setList
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 260, ideal: 320)
        #endif
    } detail: {
      detail
    }
  }

  private var setList: some View { setList(selectsOnTap: false) }

  /// - Parameter selectsOnTap: Outside a split view's sidebar, iPhone lists
  ///   don't select rows on tap, so the book layout's rows are buttons.
  private func setList(selectsOnTap: Bool) -> some View {
    List(selection: $selection) {
      // Mounted even when empty, so the first set added still drops in.
      if searchText.isEmpty {
        Section {
          CollectionHeader(sets: sets)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
      }
      ForEach(sections) { section in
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
              Button("Delete Set", systemImage: "trash", role: .destructive) { delete(set) }
            }
            .swipeActions(edge: .leading) {
              Button("Edit", systemImage: "pencil") { editingSet = set }
                .tint(BrickColor.blue.fill)
            }
            // Custom swipe actions turn off the one .onDelete would add, so it's spelled out.
            .swipeActions(edge: .trailing) {
              Button("Delete", systemImage: "trash", role: .destructive) { delete(set) }
            }
          }
          .onDelete { offsets in
            offsets.map { section.items[$0] }.forEach(delete)
          }
        } header: {
          SectionHeader(title: section.title, count: section.items.count, isTheme: sortOrder == .theme)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .overlay {
      if sets.isEmpty {
        ContentUnavailableView {
          Label("No Sets Yet", systemImage: "square.stack.3d.up")
        } description: {
          Text("Add a set to start tracking its rebuild.")
        } actions: {
          Button("Add Set", systemImage: "plus") { isAddingSet = true }
            .buttonStyle(.brick)
        }
      } else if sections.isEmpty {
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
    .searchable(text: $searchText, prompt: "Name, number or theme")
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
                Text(filterTitle(filter)).tag(filter)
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
        Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
      }
    }
  }

  @ViewBuilder
  private var detail: some View {
    if let selection {
      SetDetailView(set: selection)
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

  /// "Built Sets (8)", so the menu also shows how the collection splits.
  private func filterTitle(_ filter: SetKindFilter) -> String {
    "\(filter.title) (\(SetOrganizer.filter(sets, by: filter).count))"
  }

  private func delete(_ set: LegoSet) {
    pendingSelection?.cancel()
    if editingSet == set { editingSet = nil }
    if selection == set { selection = nil }
    modelContext.delete(set)
  }
}

/// The collection as a stack of bricks with its totals. Adding a set drops
/// a brick on top.
private struct CollectionHeader: View {
  let sets: [LegoSet]

  private var counts: CollectionCounts { CollectionCounts(sets) }

  var body: some View {
    HStack(alignment: .bottom, spacing: 16) {
      BrickStackView(count: sets.count, maximumVisible: 4, dropDistance: 90, brickWidth: 64)
      VStack(alignment: .leading, spacing: 4) {
        Text(sets.count == 1 ? "1 set" : "\(sets.count) sets")
          .font(.brick(.title2))
          .foregroundStyle(BrickPalette.ink)
        Text(counts.rebuildSummary)
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.inkSecondary)
        if let builtSummary = counts.builtSummary {
          Text(builtSummary)
            .font(.brick(.subheadline, weight: .semibold))
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 6)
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
      if set.kind == .built {
        BrickTag(SetKind.built.statusTitle, color: .charcoal)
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

import SwiftData
import SwiftUI

struct ContentView: View {
  @Environment(\.modelContext) private var modelContext
  @Query private var sets: [LegoSet]
  @AppStorage("setSortOrder") private var sortOrder: SetSortOrder = .theme
  @State private var selection: LegoSet?
  @State private var searchText = ""
  @State private var isAddingSet = false

  private var sections: [SetSection<LegoSet>] {
    SetOrganizer.sections(
      for: sets.filter { SetOrganizer.matches($0, query: searchText) },
      order: sortOrder
    )
  }

  var body: some View {
    NavigationSplitView {
      List(selection: $selection) {
        ForEach(sections) { section in
          Section("\(section.title) (\(section.items.count))") {
            ForEach(section.items) { set in
              SetRow(set: set)
                .tag(set)
                .contextMenu {
                  Button("Delete Set", systemImage: "trash", role: .destructive) { delete(set) }
                }
            }
            .onDelete { offsets in
              offsets.map { section.items[$0] }.forEach(delete)
            }
          }
        }
      }
      .overlay {
        if sets.isEmpty {
          ContentUnavailableView("No Sets Yet", systemImage: "square.stack.3d.up", description: Text("Add a set to start tracking its rebuild."))
        } else if sections.isEmpty {
          ContentUnavailableView.search(text: searchText)
        }
      }
      .searchable(text: $searchText, prompt: "Name, number or theme")
      .navigationTitle("My Sets")
      #if os(macOS)
      .navigationSplitViewColumnWidth(min: 260, ideal: 320)
      #endif
      .toolbar {
        ToolbarItem {
          Menu("Sort", systemImage: "arrow.up.arrow.down") {
            Picker("Sort by", selection: $sortOrder) {
              ForEach(SetSortOrder.allCases) { order in
                Text(order.title).tag(order)
              }
            }
          }
        }
        ToolbarItem(placement: .primaryAction) {
          Button("Add Set", systemImage: "plus") { isAddingSet = true }
        }
      }
    } detail: {
      if let selection {
        SetDetailView(set: selection)
      } else {
        ContentUnavailableView("Select a Set", systemImage: "shippingbox", description: Text("Pick a set to update its rebuild progress and photos."))
      }
    }
    .sheet(isPresented: $isAddingSet) {
      AddSetView { newSet in selection = newSet }
    }
    .task { SeedImporter.seedIfNeeded(modelContext) }
  }

  private func delete(_ set: LegoSet) {
    if selection == set { selection = nil }
    modelContext.delete(set)
  }
}

private struct SetRow: View {
  let set: LegoSet

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        Text(set.name)
          .font(.headline)
        Spacer()
        Text(set.buildProgress, format: .percent.precision(.fractionLength(0)))
          .font(.subheadline.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      ProgressView(value: set.buildProgress)
      Text(set.setNumber.isEmpty ? "Set number unknown" : "#\(set.setNumber)")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
  }
}

#Preview {
  ContentView()
    .modelContainer(for: [LegoSet.self, SetPhoto.self], inMemory: true)
}

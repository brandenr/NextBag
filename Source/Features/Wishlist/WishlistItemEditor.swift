import NextBagKit
import SwiftData
import SwiftUI

/// Changes how much a wishlist set is wanted and its note. Nothing is
/// saved until Save.
struct WishlistItemEditor: View {
  let item: WishlistItem

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @State private var priority: WishlistPriority
  @State private var note: String
  @State private var errorMessage: String?

  init(item: WishlistItem) {
    self.item = item
    _priority = State(initialValue: item.priority)
    _note = State(initialValue: item.note)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack(spacing: 12) {
            WishlistThumbnail(item: item, edge: 64)
            VStack(alignment: .leading, spacing: 2) {
              Text(item.name)
                .font(.brick(.headline, weight: .bold))
              Text(verbatim: "#\(SetDetailsDraft.cleanedSetNumber(item.setNumber))")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(BrickPalette.inkSecondary)
            }
          }
        }
        Section("How Much You Want It") {
          WishlistPriorityPicker(selection: $priority)
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Section("Note") {
          TextField("Where you saw it, a gift idea…", text: $note, axis: .vertical)
            .lineLimit(3...8)
        }
        if let errorMessage {
          Section {
            Text(errorMessage)
              .foregroundStyle(.red)
          }
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Wishlist Set")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 400, minHeight: 420)
    #endif
  }

  private func save() {
    // Removed meanwhile, here or on another device.
    guard !item.isDeleted, item.modelContext != nil else {
      dismiss()
      return
    }
    do {
      try Wishlist.update(item, priority: priority, note: note, in: modelContext)
      dismiss()
    } catch {
      // Already logged by `Wishlist.update`.
      errorMessage = String(localized: "The changes couldn't be saved. Try again.")
    }
  }
}

/// A picker for how much a set is wanted, highest first.
struct WishlistPriorityPicker: View {
  @Binding var selection: WishlistPriority

  var body: some View {
    Picker("How Much You Want It", selection: $selection) {
      ForEach(WishlistPriority.allCases.reversed()) { priority in
        Label(priority.title, systemImage: priority.symbolName).tag(priority)
      }
    }
  }
}

import SwiftData
import SwiftUI

struct AddSetView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  var onAdd: (LegoSet) -> Void = { _ in }

  @State private var name = ""
  @State private var setNumber = ""
  @State private var theme = ""

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var trimmedTheme: String { theme.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack {
      Form {
        TextField("Name", text: $name)
        TextField("Set number", text: $setNumber)
        TextField("Theme", text: $theme)
        if !trimmedTheme.isEmpty {
          // Shows the brick color the theme gets across the app.
          LabeledContent("Theme brick") { BrickTag(theme: trimmedTheme) }
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .navigationTitle("Add Set")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add", action: add)
            .disabled(trimmedName.isEmpty)
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 360, minHeight: 240)
    #endif
  }

  private func add() {
    let newSet = LegoSet(
      setNumber: setNumber.trimmingCharacters(in: .whitespacesAndNewlines),
      name: trimmedName,
      theme: trimmedTheme
    )
    modelContext.insert(newSet)
    onAdd(newSet)
    dismiss()
  }
}

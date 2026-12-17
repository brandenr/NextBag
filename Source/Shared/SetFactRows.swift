import SwiftUI

/// The facts every set page shows, owned or not: name, number, theme and
/// pieces, with "Unknown" or "None" for what's missing. Rows only; the page
/// puts them in its own section.
struct SetFactRows: View {
  let name: String
  let setNumber: String
  let theme: String
  let pieceCount: Int?

  var body: some View {
    LabeledContent("Name", value: name)
    LabeledContent("Set number") {
      if setNumber.isEmpty {
        Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
      } else {
        Text(setNumber).monospacedDigit()
      }
    }
    LabeledContent("Theme") {
      if theme.isEmpty {
        Text("None").foregroundStyle(BrickPalette.inkSecondary)
      } else {
        BrickTag(theme: theme)
      }
    }
    LabeledContent("Pieces") {
      if let pieceCount {
        Text(pieceCount, format: .number).monospacedDigit()
      } else {
        Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
      }
    }
  }
}

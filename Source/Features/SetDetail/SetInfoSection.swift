import NextBagKit
import SwiftUI

/// The set page's facts: name, number, theme, pieces, kind, bags and where
/// it's stored. Read only; Edit opens `SetEditorView`.
struct SetInfoSection: View {
  let set: LegoSet

  var body: some View {
    Section {
      SetFactRows(name: set.name, setNumber: set.setNumber, theme: set.theme, pieceCount: set.pieceCount)
      LabeledContent("Kind", value: set.kind.title)
      if set.kind.tracksBags {
        LabeledContent("Bags") {
          if set.bagCount > 0 {
            Text("\(set.bagsDone) of \(set.bagCount) done").monospacedDigit()
          } else {
            Text("Not counted").foregroundStyle(BrickPalette.inkSecondary)
          }
        }
      }
      if !set.storageSpot.isEmpty {
        LabeledContent("Stored in", value: set.storageSpot)
      }
    } header: {
      Text("Set")
    }
  }
}

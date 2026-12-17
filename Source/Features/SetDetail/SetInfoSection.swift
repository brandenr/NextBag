import NextBagKit
import SwiftUI

/// The set page's facts: name, number, theme, pieces, kind, bags and where
/// it's stored. Read only; Edit opens `SetEditorView`.
struct SetInfoSection: View {
  let set: LegoSet

  var body: some View {
    Section {
      LabeledContent("Name", value: set.name)
      LabeledContent("Set number") {
        if set.setNumber.isEmpty {
          Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
        } else {
          Text(set.setNumber).monospacedDigit()
        }
      }
      LabeledContent("Theme") {
        if set.theme.isEmpty {
          Text("None").foregroundStyle(BrickPalette.inkSecondary)
        } else {
          BrickTag(theme: set.theme)
        }
      }
      LabeledContent("Pieces") {
        if let pieceCount = set.pieceCount {
          Text(pieceCount, format: .number).monospacedDigit()
        } else {
          Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
        }
      }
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

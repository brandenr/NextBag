import NextBagKit
import SwiftData
import SwiftUI

/// An owned set's minifigures: `MinifiguresSection` for the set's number,
/// with the figures marked missing saved on `LegoSet.missingMinifigures`.
///
/// Place it inside a `Form` or `List`, like `MinifiguresSection`.
struct SetMinifiguresSection: View {
  let set: LegoSet

  @Environment(\.modelContext) private var modelContext

  var body: some View {
    MinifiguresSection(
      setNumber: set.setNumber,
      marking: .stored(in: set, at: \.missingMinifigures, context: modelContext)
    )
  }
}

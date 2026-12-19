import NextBagKit
import SwiftData
import SwiftUI

/// An owned set's parts list: `PartsListSection` for the set's number, with
/// the pieces marked missing saved on `LegoSet.missingParts`.
///
/// Place it inside a `Form` or `List`, like `PartsListSection`.
struct SetPartsSection: View {
  let set: LegoSet

  @Environment(\.modelContext) private var modelContext

  var body: some View {
    PartsListSection(
      setNumber: set.setNumber,
      marking: .stored(in: set, at: \.missingParts, context: modelContext)
    )
  }
}

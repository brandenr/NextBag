import Foundation
import NextBagKit
import OSLog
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
      marking: MissingPiecesMarking(current: { set.missingParts }, save: saveMissing)
    )
  }

  /// Saves new missing counts. On failure puts back only this change: a
  /// rollback would also throw away the page's unsaved notes.
  private func saveMissing(_ missing: MissingParts) -> Bool {
    let before = set.missingParts
    set.missingParts = missing
    do {
      try modelContext.save()
      return true
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving missing pieces failed: \(error.localizedDescription, privacy: .public)")
      set.missingParts = before
      return false
    }
  }
}

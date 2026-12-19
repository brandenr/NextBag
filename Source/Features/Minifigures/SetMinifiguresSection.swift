import Foundation
import NextBagKit
import OSLog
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
      marking: MissingMinifiguresMarking(current: { set.missingMinifigures }, save: saveMissing)
    )
  }

  /// Saves new missing counts. On failure puts back only this change: a
  /// rollback would also throw away the page's unsaved notes.
  private func saveMissing(_ missing: MissingMinifigures) -> Bool {
    let before = set.missingMinifigures
    set.missingMinifigures = missing
    do {
      try modelContext.save()
      return true
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving missing minifigures failed: \(error.localizedDescription, privacy: .public)")
      set.missingMinifigures = before
      return false
    }
  }
}

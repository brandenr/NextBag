import Foundation
import OSLog
import SwiftData

/// Keeps the typed lists (schema version 5, issue 38) in step with the text
/// they copy. The text stays what's read until every device runs a build
/// that writes both; then a later build can read the typed lists and stop
/// writing the text.
public extension LegoSet {
  /// Copies the stored text into the typed lists, writing only what
  /// differs. Call it after setting one of the `…Raw` fields directly, such
  /// as when a failed save puts the text back.
  func syncTypedLists() {
    syncMissingPartList()
    syncMissingMinifigureList()
    syncInstructionBooklets()
  }

  /// Brings every set's typed lists in step and saves. Sets made or changed
  /// by older builds, here or synced from another device, have only the
  /// text. A failed save is logged and left for the next save to retry,
  /// since a rollback would also throw away other unsaved edits.
  static func syncTypedLists(in context: ModelContext) {
    do {
      for set in try context.fetch(FetchDescriptor<LegoSet>()) {
        set.syncTypedLists()
      }
      if context.hasChanges { try context.save() }
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Syncing typed lists failed: \(error.localizedDescription, privacy: .public)")
    }
  }
}

extension LegoSet {
  func syncMissingPartList() {
    let entries = missingParts.entries
    if missingPartList != entries { missingPartList = entries }
  }

  func syncMissingMinifigureList() {
    let entries = missingMinifigures.entries
    if missingMinifigureList != entries { missingMinifigureList = entries }
  }

  func syncInstructionBooklets() {
    let booklets = savedBooklets
    if instructionBooklets != booklets { instructionBooklets = booklets }
  }
}

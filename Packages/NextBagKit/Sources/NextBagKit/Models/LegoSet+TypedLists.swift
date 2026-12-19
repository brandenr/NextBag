import Foundation
import OSLog
import SwiftData

/// Keeps the typed lists (schema version 5, issue 38) in step with the text
/// they copy. The text stays what's read until every device runs a build
/// that writes both; then a later build can read the typed lists and stop
/// writing the text.
public extension LegoSet {
  /// Copies the stored text into the typed lists, writing only what
  /// differs, and says whether it wrote. Call it after setting one of the
  /// `…Raw` fields directly, such as when a failed save puts the text back.
  @discardableResult
  func syncTypedLists() -> Bool {
    let parts = setIfChanged(missingParts.entries, at: \.missingPartList)
    let figures = setIfChanged(missingMinifigures.entries, at: \.missingMinifigureList)
    let booklets = setIfChanged(savedBooklets, at: \.instructionBooklets)
    return parts || figures || booklets
  }

  /// Brings every set's typed lists in step and saves. Sets made or changed
  /// by older builds, here or synced from another device, have only the
  /// text. A failed save is logged and left for the next save to retry,
  /// since a rollback would also throw away other unsaved edits.
  static func syncTypedLists(in context: ModelContext) {
    do {
      var changed = false
      for set in try context.fetch(FetchDescriptor<LegoSet>()) {
        if set.syncTypedLists() { changed = true }
      }
      if changed { try context.save() }
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Syncing typed lists failed: \(error.localizedDescription, privacy: .public)")
    }
  }
}

extension LegoSet {
  /// Writes a typed list only when it differs, so an unchanged set isn't
  /// saved and synced again. True when it wrote.
  @discardableResult
  func setIfChanged<Value: Equatable>(_ value: Value, at field: ReferenceWritableKeyPath<LegoSet, Value?>) -> Bool {
    guard self[keyPath: field] != value else { return false }
    self[keyPath: field] = value
    return true
  }
}

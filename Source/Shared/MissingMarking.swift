import Foundation
import NextBagKit
import OSLog
import SwiftData

/// Marks of what an owned set is missing (pieces, minifigures): what's
/// marked now and how to save a change. A catalog set's lists have none.
struct MissingMarking<Value> {
  /// Reads the stored marks each time, so two quick changes in a row each
  /// start from the latest marks rather than from the last redraw.
  var current: () -> Value
  /// Saves new marks. False when the save failed.
  var save: (Value) -> Bool

  var missing: Value { current() }
}

typealias MissingPiecesMarking = MissingMarking<MissingParts>
typealias MissingMinifiguresMarking = MissingMarking<MissingMinifigures>

extension MissingMarking {
  /// Marks kept in one of a set's fields and saved with the set's context.
  /// A failed save puts back only this field: a rollback would also throw
  /// away the page's unsaved notes.
  static func stored(
    in set: LegoSet,
    at field: ReferenceWritableKeyPath<LegoSet, Value>,
    context: ModelContext
  ) -> MissingMarking {
    MissingMarking(current: { set[keyPath: field] }) { missing in
      let before = set[keyPath: field]
      set[keyPath: field] = missing
      do {
        try context.save()
        return true
      } catch {
        Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
          .error("Saving missing marks failed: \(error.localizedDescription, privacy: .public)")
        set[keyPath: field] = before
        return false
      }
    }
  }
}

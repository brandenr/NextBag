import Foundation

/// The words for deleting sets from the list: the confirmation and the
/// Undo toast. Plain functions, so they're tested apart from the view.
enum SetDeletionWording {
  /// "Delete “Millennium Falcon”?", "Delete this set?" or "Delete 3 sets?".
  /// `name` is the set's name when there's one set.
  static func confirmationTitle(count: Int, name: String) -> String {
    if count == 1 {
      return name.isEmpty ? String(localized: "Delete this set?") : String(localized: "Delete \u{201C}\(name)\u{201D}?")
    }
    return String(localized: "Delete \(count) sets?")
  }

  static func buttonTitle(count: Int) -> String {
    String(localized: "Delete \(count) Sets")
  }

  /// Says the delete reaches every device, and how many photos go too.
  static func confirmationMessage(setCount: Int, photoCount: Int) -> String {
    // The count isn't shown, so these are two strings, not a plural.
    let removes = setCount == 1
      ? String(localized: "This removes it from all your devices.")
      : String(localized: "This removes them from all your devices.")
    guard photoCount > 0 else { return removes }
    let photos = setCount == 1
      ? String(localized: "Its \(photoCount) photos go too.")
      : String(localized: "Their \(photoCount) photos go too.")
    return removes + " " + photos
  }

  /// The Undo toast: the set's name, or how many sets went.
  static func undoMessage(count: Int, name: String) -> String {
    count == 1 && !name.isEmpty ? String(localized: "\(name) deleted") : String(localized: "\(count) sets deleted")
  }
}

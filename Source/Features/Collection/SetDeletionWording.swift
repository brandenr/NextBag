import Foundation

/// The words for deleting sets from the list: the confirmation and the
/// Undo toast. Plain functions, so they're tested apart from the view.
enum SetDeletionWording {
  /// "Delete “Millennium Falcon”?", "Delete this set?" or "Delete 3 sets?".
  /// `name` is the set's name when there's one set.
  static func confirmationTitle(count: Int, name: String) -> String {
    if count == 1 {
      return name.isEmpty ? "Delete this set?" : "Delete \u{201C}\(name)\u{201D}?"
    }
    return "Delete \(count) sets?"
  }

  static func buttonTitle(count: Int) -> String {
    count == 1 ? "Delete Set" : "Delete \(count) Sets"
  }

  /// Says the delete reaches every device, and how many photos go too.
  static func confirmationMessage(setCount: Int, photoCount: Int) -> String {
    let photoNote = switch photoCount {
    case 0: ""
    case 1: setCount == 1 ? " Its photo goes too." : " Their 1 photo goes too."
    default: setCount == 1 ? " Its \(photoCount) photos go too." : " Their \(photoCount) photos go too."
    }
    let them = setCount == 1 ? "it" : "them"
    return "This removes \(them) from all your devices.\(photoNote)"
  }

  /// The Undo toast: the set's name, or how many sets went.
  static func undoMessage(count: Int, name: String) -> String {
    count == 1 && !name.isEmpty ? "\(name) deleted" : "\(count) sets deleted"
  }
}

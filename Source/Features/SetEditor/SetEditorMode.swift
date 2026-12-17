import NextBagKit

extension SetEditorView {
  /// What the form is for: adding a set, blank or prefilled, or editing one.
  enum Mode {
    case add
    /// Adds a set whose details are filled in already, such as one picked
    /// from the catalog. The person can still change them, and Cancel saves
    /// nothing.
    case addPrefilled(SetDetailsDraft)
    case edit(LegoSet)

    /// The details the form opens with.
    var openingDraft: SetDetailsDraft {
      switch self {
      case .add: SetDetailsDraft()
      case .addPrefilled(let draft): draft
      case .edit(let set): SetDetailsDraft(set)
      }
    }

    var isAdding: Bool {
      if case .edit = self { return false }
      return true
    }

    /// Only a blank add offers to find the set from a photo of its pieces;
    /// a prefilled one already knows the set.
    var offersPhotoLookup: Bool {
      if case .add = self { return true }
      return false
    }
  }
}

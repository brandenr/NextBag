import Foundation
import NextBagKit

/// What saving the editor can change on a set, kept so a failed save can
/// put it back exactly.
struct SavedSetState {
  let set: LegoSet
  let details: SetDetailsDraft
  let storedKind: String
  let bagCount: Int
  let bagsDone: Int
  let progress: Double
  let instructionsRaw: String
  let instructionsCheckedAt: Date?

  init(_ set: LegoSet) {
    self.set = set
    details = SetDetailsDraft(set)
    storedKind = set.kindRawValue
    bagCount = set.bagCount
    bagsDone = set.bagsDone
    progress = set.buildProgress
    instructionsRaw = set.instructionsRaw
    instructionsCheckedAt = set.instructionsCheckedAt
  }

  func restore() {
    details.restore(set)
    // The stored text, so a kind this build doesn't know survives too.
    set.kindRawValue = storedKind
    // Exactly as they were: putting the old bag count back through
    // `setBagCount` would round the progress to whole bags.
    set.bagCount = bagCount
    set.bagsDone = bagsDone
    set.buildProgress = progress
    // A changed set number clears saved instructions; put them back too.
    set.instructionsRaw = instructionsRaw
    set.instructionsCheckedAt = instructionsCheckedAt
    set.syncTypedLists()
  }
}

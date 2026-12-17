import Foundation

/// What adding a bag did.
public nonisolated enum AddBagOutcome: Equatable, Sendable {
  /// Bag `done` of `count` is now built.
  case added(done: Int, count: Int)
  /// Every bag was built already.
  case allBuilt(count: Int)
  /// The set isn't a new build with its bags counted.
  case notTrackingBags

  /// What Siri says about it.
  public func answer(setName: String) -> String {
    switch self {
    case .added(let done, let count) where done >= count:
      String(localized: "That was the last bag. \(setName) is built!", bundle: .module)
    case .added(let done, let count):
      String(localized: "Bag \(done) of \(count) is built on \(setName).", bundle: .module)
    case .allBuilt(let count):
      String(localized: "All \(count) bags of \(setName) are built already.", bundle: .module)
    case .notTrackingBags:
      String(localized: "\(setName) isn't tracked bag by bag. You can update its progress in Next Bag.", bundle: .module)
    }
  }
}

public extension LegoSet {
  /// Marks the next bag built, if the set is a new build with bags left.
  /// The caller saves.
  func addNextBag(now: Date = .now) -> AddBagOutcome {
    guard tracksBags else { return .notTrackingBags }
    guard bagsDone < bagCount else { return .allBuilt(count: bagCount) }
    setBagsDone(bagsDone + 1, now: now)
    return .added(done: bagsDone, count: bagCount)
  }
}

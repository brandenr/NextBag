/// Bookkeeping for quick edits that save once they settle, such as progress
/// taps that each animate before saving. Several taps in a row make one run
/// of edits per item: the run remembers how the item was before its first
/// edit, and only the latest edit saves. A failed save can then put back the
/// item as it was before the whole run, not just before the last tap.
///
/// Runs are kept per item, so a page that switches items (the iPad and Mac
/// detail pane) never saves or restores one item with another's state.
public nonisolated struct CoalescedEdits<Key: Hashable, Start> {
  private nonisolated struct Run {
    var start: Start
    var latest: Int
  }

  private var runs: [Key: Run] = [:]
  private var counter = 0

  public init() {}

  /// Numbers a new edit on `key`. `start` is read only when the item has no
  /// unsaved edits, so it captures the item before the run began.
  public mutating func begin(_ key: Key, start: () -> Start) -> Int {
    counter += 1
    runs[key] = Run(start: runs[key]?.start ?? start(), latest: counter)
    return counter
  }

  /// Whether `number` is still the newest edit on `key`.
  public func isLatest(_ number: Int, for key: Key) -> Bool {
    runs[key]?.latest == number
  }

  /// Ends the run when `number` is its newest edit, handing back how the item
  /// was before the run so a failed save can restore it. Nil when a later
  /// edit is waiting to save, or the run already ended.
  public mutating func finish(_ number: Int, for key: Key) -> Start? {
    guard let run = runs[key], run.latest == number else { return nil }
    runs[key] = nil
    return run.start
  }

  /// Whether `key` has edits waiting to save.
  public func hasPending(_ key: Key) -> Bool { runs[key] != nil }
}

import Foundation

/// Something picked inside a sheet, such as a set to open, held until the
/// sheet has finished closing and then handed on.
///
/// Opening a set's page while a sheet is still animating away can leave the
/// page's navigation bar with a blank title on iPhone: the page shows the
/// right set, but the large title reads as empty. A fixed wait after the
/// pick wasn't enough on a busy device, where the sheet took longer to
/// close, so the pick now waits for the sheet's `onDismiss`.
///
/// Keep one in `@State` per screen, call `pick(_:after:)` from the sheet,
/// and `sheetClosed(then:)` from that sheet's `onDismiss`.
final class SheetPick<Item> {
  private var picked: Item?
  private var earliest = ContinuousClock.now
  private var handOff: Task<Void, Never>?

  /// Whether a pick is waiting on its sheet or its delay.
  var isPending: Bool { picked != nil || handOff != nil }

  /// Holds `item` until the sheet closes. `delay` holds it at least that
  /// long from now even when the sheet closes sooner, so an animation the
  /// pick set off (a new set's brick landing) can finish first.
  func pick(_ item: Item, after delay: Duration = .zero) {
    cancel()
    picked = item
    earliest = .now + delay
  }

  /// Call from the sheet's `onDismiss`: hands on the picked item, if any,
  /// once its delay is up. `then` isn't called after `cancel()`.
  func sheetClosed(then open: @escaping (Item) -> Void) {
    guard let item = picked else { return }
    picked = nil
    let earliest = earliest
    handOff = Task { [weak self] in
      try? await Task.sleep(until: earliest, clock: .continuous)
      guard !Task.isCancelled else { return }
      self?.handOff = nil
      open(item)
    }
  }

  /// Drops a pick that's waiting, as when the person picks something else
  /// or the picked set is deleted first.
  func cancel() {
    handOff?.cancel()
    handOff = nil
    picked = nil
  }
}

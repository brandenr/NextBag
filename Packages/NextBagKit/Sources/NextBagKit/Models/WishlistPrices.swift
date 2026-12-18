import Foundation
import OSLog
import SwiftData

/// Keeps wishlist entries' retail prices (issue 28) current, so the list
/// can show and sort by them. Prices are saved on the entry and sync with
/// it, so another device doesn't look the same set up again.
public enum WishlistPrices {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Prices")

  /// How long a saved price is trusted before the list looks it up again.
  public nonisolated static let refreshAfter: TimeInterval = 7 * 24 * 60 * 60
  /// Most lookups one visit to the list starts, so a long list can't use
  /// up the key's daily allowance at once; the rest wait for the next visit.
  public nonisolated static let lookupsPerRefresh = 20

  /// Whether an entry's price is missing or older than `refreshAfter`.
  public static func needsRefresh(_ item: WishlistItem, now: Date = .now) -> Bool {
    guard SetDetailsDraft.catalogSetNumber(item.setNumber) != nil else { return false }
    guard let checked = item.priceCheckedAt else { return true }
    return now.timeIntervalSince(checked) >= refreshAfter
  }

  /// Saves a lookup's answer on an entry. Nil (the source doesn't know the
  /// set) or no price clears the retail price but still notes the check.
  /// A target price in another currency keeps its currency, and then the
  /// retail price is left as it was. Throws when the save fails, after
  /// putting the entry back as it was.
  public static func record(_ info: RetailInfo?, on item: WishlistItem, checkedAt: Date = .now, in context: ModelContext) throws {
    guard !item.isDeleted else { return }
    let before = (retail: item.retailPrice, currency: item.currencyCode, checked: item.priceCheckedAt)
    let currency = info?.currencyCode ?? item.currencyCode
    if item.targetPrice == nil || item.currencyCode == currency {
      item.retailPrice = info?.price
      item.currencyCode = currency
    }
    item.priceCheckedAt = checkedAt
    do {
      try context.save()
    } catch {
      logger.error("Saving a wishlist price failed: \(error.localizedDescription, privacy: .public)")
      item.retailPrice = before.retail
      item.currencyCode = before.currency
      item.priceCheckedAt = before.checked
      throw error
    }
  }

  /// Looks up entries whose price is missing or old, one at a time, up to
  /// `limit`, saving each answer as it comes. Stops at a failure that would
  /// fail the rest the same way (no key, daily limit, offline) and returns
  /// it; other failures skip that entry until the next visit.
  @discardableResult
  public static func refresh(
    _ items: [WishlistItem],
    region: RetailRegion,
    lookup: RetailPriceLookup,
    provider: any PriceProvider,
    context: ModelContext,
    limit: Int = lookupsPerRefresh,
    now: Date = .now
  ) async -> ServiceFailure? {
    let due = items.filter { needsRefresh($0, now: now) }.prefix(limit)
    for item in due {
      guard !Task.isCancelled else { return .cancelled }
      let setNumber = item.setNumber
      do {
        let info = try await lookup.info(forSet: setNumber, region: region, using: provider, now: now)
        // The entry may have been removed or renumbered while waiting.
        guard !item.isDeleted, item.setNumber == setNumber else { continue }
        try record(info, on: item, checkedAt: now, in: context)
      } catch {
        let failure = ServiceFailure(error)
        if failure.stopsEverySet { return failure }
        logger.error("Looking up a wishlist price failed: \(error.localizedDescription, privacy: .public)")
      }
    }
    return nil
  }
}

import Foundation
import NextBagKit
import Observation

/// Finds a set's LEGO.com price for `RetailPriceSection` through the
/// shared `RetailPriceLookup`, so a set seen before shows at once without
/// spending a call. Holds where the lookup stands; the section only draws it.
@Observable
final class RetailPriceModel {
  nonisolated enum Phase: Equatable, Sendable {
    case loading
    case loaded(RetailInfo)
    /// Brickset doesn't know the set, or lists no LEGO.com price or dates for it.
    case unlisted
    /// Something to tell the user, such as no connection.
    case failed(String)
    /// There's no Brickset key, or Brickset turned it down.
    case needsKey
  }

  private(set) var phase = Phase.loading
  /// The set number `phase` belongs to; another number reads as loading.
  private(set) var setNumber: String?
  /// Counts lookups, so one that a newer lookup replaced stops writing.
  @ObservationIgnored private var generation = 0

  func currentPhase(for setNumber: String) -> Phase {
    self.setNumber == setNumber ? phase : .loading
  }

  /// Shows the set's price, from the cache when it's fresh. Returns what a
  /// finished lookup found (nil when Brickset doesn't know the set), or
  /// nothing when it failed or a newer lookup replaced it.
  @discardableResult
  func load(
    setNumber: String, region: RetailRegion, lookup: RetailPriceLookup, provider: any PriceProvider
  ) async -> RetailInfo?? {
    generation += 1
    let current = generation
    self.setNumber = setNumber
    if let cached = lookup.freshAnswer(forSet: setNumber, region: region) {
      phase = Self.phase(for: cached)
      return cached
    }
    phase = .loading
    do {
      let info = try await lookup.info(forSet: setNumber, region: region, using: provider)
      guard current == generation else { return nil }
      phase = Self.phase(for: info)
      return .some(info)
    } catch {
      guard current == generation else { return nil }
      phase = (error as? ServiceError)?.isNotConfigured == true ? .needsKey : .failed(Self.describe(error))
      return nil
    }
  }

  /// A set Brickset knows with neither a price nor dates has nothing to show.
  nonisolated static func phase(for info: RetailInfo?) -> Phase {
    guard let info, info.price != nil || info.status() != .unknown else { return .unlisted }
    return .loaded(info)
  }

  nonisolated static func describe(_ error: any Error) -> String {
    switch ServiceFailure(error) {
    case .offline, .unreachable:
      String(localized: "Couldn't reach Brickset. Check your connection and try again.")
    case .needsKey:
      String(localized: "Add or check your Brickset key in Settings to see prices.")
    case .notFound:
      String(localized: "Brickset has no LEGO.com price for this set.")
    case .busy:
      String(localized: "Brickset's daily limit for your key is used up. Try again tomorrow.")
    case .cancelled, .other:
      String(localized: "The price couldn't be loaded this time. Try again.")
    }
  }
}

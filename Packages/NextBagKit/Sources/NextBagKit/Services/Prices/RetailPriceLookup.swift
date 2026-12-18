import Foundation
import Observation
import OSLog

/// What price lookups found, per set and region, kept between launches so
/// repeat views spend no calls: a Brickset key allows only about 100 set
/// lookups a day. An answer is fresh for `maxAge` (a week), and kept a
/// while longer so a list can still show it while it's looked up again.
public final class RetailPriceCache {
  public nonisolated static let defaultMaxAge: Duration = .seconds(7 * 24 * 60 * 60)
  /// Answers older than this many `maxAge`s are dropped when the cache saves.
  nonisolated static let keptAges: Double = 4

  /// One lookup's answer. `info` is nil when the source doesn't know the set.
  nonisolated struct Entry: Codable, Equatable, Sendable {
    var info: RetailInfo?
    var checkedAt: Date
  }

  /// Nil keeps the cache in memory only (tests and previews).
  private let defaults: UserDefaults?
  private let maxAge: TimeInterval
  private var entries: [String: Entry]

  public init(defaults: UserDefaults? = .standard, maxAge: Duration = RetailPriceCache.defaultMaxAge) {
    self.defaults = defaults
    self.maxAge = TimeInterval(maxAge.components.seconds)
    if let data = defaults?.data(forKey: SettingsKey.retailPriceCache) {
      do {
        entries = try JSONDecoder().decode([String: Entry].self, from: data)
      } catch {
        Logger(subsystem: "com.goplaysoftware.nextbag", category: "Prices")
          .error("Reading saved prices failed: \(error.localizedDescription, privacy: .public)")
        entries = [:]
      }
    } else {
      entries = [:]
    }
  }

  /// The answer for a set if it's still fresh. `.some(nil)` means the
  /// source recently said it doesn't know the set.
  func freshAnswer(for setNumber: String, region: RetailRegion, now: Date = .now) -> RetailInfo?? {
    guard let key = Self.key(setNumber, region), let entry = entries[key],
          now.timeIntervalSince(entry.checkedAt) < maxAge
    else { return nil }
    return .some(entry.info)
  }

  /// The last answer found for a set, fresh or not.
  func latestInfo(for setNumber: String, region: RetailRegion) -> RetailInfo? {
    Self.key(setNumber, region).flatMap { entries[$0]?.info }
  }

  func store(_ info: RetailInfo?, for setNumber: String, region: RetailRegion, now: Date = .now) {
    guard let key = Self.key(setNumber, region) else { return }
    entries[key] = Entry(info: info, checkedAt: now)
    entries = entries.filter { now.timeIntervalSince($0.value.checkedAt) < maxAge * Self.keptAges }
    guard let defaults else { return }
    do {
      defaults.set(try JSONEncoder().encode(entries), forKey: SettingsKey.retailPriceCache)
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Prices")
        .error("Saving prices failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// "75316-1#US": the catalog number keeps its variant, so "6038-1" and
  /// "6038-2" stay apart, and "75316" is the same set as "75316-1".
  nonisolated static func key(_ setNumber: String, _ region: RetailRegion) -> String? {
    SetDetailsDraft.catalogSetNumber(setNumber).map { $0.lowercased() + "#" + region.rawValue }
  }
}

/// Looks up retail prices through a `PriceProvider`, answering from the
/// cache while it's fresh and sharing one request among callers asking for
/// the same set at once (a set page and the wishlist, say). One lives in
/// the app's environment.
@Observable
public final class RetailPriceLookup {
  private let cache: RetailPriceCache
  @ObservationIgnored private var inFlight: [String: Task<RetailInfo?, any Error>] = [:]
  /// Bumped whenever the cache learns something, so views showing cached
  /// prices redraw.
  public private(set) var revision = 0

  public init(cache: RetailPriceCache = RetailPriceCache()) {
    self.cache = cache
  }

  /// A fresh cached answer, without a lookup: nil when there's none,
  /// `.some(nil)` when the source doesn't know the set.
  public func freshAnswer(forSet setNumber: String, region: RetailRegion, now: Date = .now) -> RetailInfo?? {
    _ = revision
    return cache.freshAnswer(for: setNumber, region: region, now: now)
  }

  /// The last price found for a set, fresh or not, for a list to show.
  public func latestInfo(forSet setNumber: String, region: RetailRegion) -> RetailInfo? {
    _ = revision
    return cache.latestInfo(for: setNumber, region: region)
  }

  /// The set's retail details, from the cache while fresh, else from the
  /// provider. Nil when the provider doesn't know the set (remembered like
  /// a price). Other failures throw and aren't remembered.
  public func info(
    forSet setNumber: String, region: RetailRegion, using provider: any PriceProvider, now: Date = .now
  ) async throws -> RetailInfo? {
    if let answer = cache.freshAnswer(for: setNumber, region: region, now: now) { return answer }
    guard let key = RetailPriceCache.key(setNumber, region) else { return nil }
    if let running = inFlight[key] { return try await running.value }

    let task = Task<RetailInfo?, any Error> {
      do {
        return try await provider.retailInfo(forSet: setNumber, region: region)
      } catch ServiceError.notFound {
        return nil
      }
    }
    inFlight[key] = task
    defer { inFlight[key] = nil }
    let info = try await task.value
    cache.store(info, for: setNumber, region: region, now: now)
    revision += 1
    return info
  }
}

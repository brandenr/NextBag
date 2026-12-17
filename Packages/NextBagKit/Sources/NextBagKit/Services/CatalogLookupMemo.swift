import Foundation

/// Remembers, per set and per kind, when a catalog lookup came back without
/// the picture or details a set lacks (the catalog has no such set, no
/// picture of it or no piece count), so a fill neither counts that as
/// missing nor asks again until a month has passed. Instructions aren't
/// covered: their own check date (`instructionsCheckedAt`) already spaces
/// those lookups out.
public final class CatalogLookupMemo {
  /// How long a lookup that found nothing is trusted.
  public nonisolated static let defaultRetryAfter: Duration = .seconds(30 * 24 * 60 * 60)
  /// Each kind's part of a saved key, such as "70708-1#picture". Never
  /// change one: they're saved on people's devices.
  private nonisolated static let kinds: [(need: CatalogNeeds, suffix: String)] = [
    (.picture, "picture"),
    (.details, "details"),
  ]

  /// Nil keeps the memo in memory only (tests and previews).
  private let defaults: UserDefaults?
  private let retryAfter: TimeInterval
  /// When each set and kind was last looked up and stayed unfilled.
  private var unfilled: [String: Date]

  public init(defaults: UserDefaults? = .standard, retryAfter: Duration = CatalogLookupMemo.defaultRetryAfter) {
    self.defaults = defaults
    self.retryAfter = TimeInterval(retryAfter.components.seconds)
    unfilled = defaults?.dictionary(forKey: SettingsKey.catalogLookupUnfilled) as? [String: Date] ?? [:]
  }

  /// What a lookup for this set should ask for: what it still needs that
  /// `available` covers, less the kinds it's resting from.
  public func lookupNeeds(for target: any CatalogPictureTarget, available: CatalogNeeds, now: Date = .now) -> CatalogNeeds {
    target.catalogNeeds.intersection(available).subtracting(restingNeeds(target.setNumber, now: now))
  }

  /// The kinds a recent lookup for this number found nothing for.
  public func restingNeeds(_ setNumber: String, now: Date = .now) -> CatalogNeeds {
    var resting: CatalogNeeds = []
    for kind in Self.kinds {
      if let tried = unfilled[Self.key(for: setNumber, kind.suffix)], now.timeIntervalSince(tried) < retryAfter {
        resting.insert(kind.need)
      }
    }
    return resting
  }

  public func isResting(_ setNumber: String, now: Date = .now) -> Bool {
    !restingNeeds(setNumber, now: now).isEmpty
  }

  /// Sets that need something `available` covers but are resting from it,
  /// for telling people why they aren't counted.
  public func restingCount(in targets: [any CatalogPictureTarget], available: CatalogNeeds, now: Date = .now) -> Int {
    targets.count { target in
      !target.catalogNeeds.intersection(available).intersection(restingNeeds(target.setNumber, now: now)).isEmpty
    }
  }

  /// Notes how a lookup went for the kinds it `asked` for: those in
  /// `stillNeeds` rest, the rest are forgotten. Kinds it didn't ask for keep
  /// what they had. Entries older than the wait are dropped on the way.
  public func record(_ setNumber: String, asked: CatalogNeeds, stillNeeds: CatalogNeeds, now: Date = .now) {
    let before = unfilled
    for kind in Self.kinds where asked.contains(kind.need) {
      unfilled[Self.key(for: setNumber, kind.suffix)] = stillNeeds.contains(kind.need) ? now : nil
    }
    unfilled = unfilled.filter { now.timeIntervalSince($0.value) < retryAfter }
    guard unfilled != before else { return }
    defaults?.set(unfilled, forKey: SettingsKey.catalogLookupUnfilled)
  }

  /// "70708-1" and " 70708-1 " are the same set.
  private nonisolated static func key(for setNumber: String, _ suffix: String) -> String {
    setNumber.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "#" + suffix
  }
}

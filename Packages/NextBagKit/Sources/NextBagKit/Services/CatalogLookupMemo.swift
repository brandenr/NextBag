import Foundation

/// Remembers sets whose last catalog lookup came back without the picture
/// or details they lack (the catalog has no such set, or no piece count for
/// it), so a fill neither counts them as missing nor asks again until a
/// month has passed. Instructions aren't covered: their own check date
/// (`instructionsCheckedAt`) already spaces those lookups out.
public final class CatalogLookupMemo {
  /// How long a lookup that found nothing is trusted.
  public nonisolated static let defaultRetryAfter: Duration = .seconds(30 * 24 * 60 * 60)
  /// What a resting set isn't looked up for.
  public nonisolated static let covers: CatalogNeeds = [.picture, .details]

  /// Nil keeps the memo in memory only (tests and previews).
  private let defaults: UserDefaults?
  private let retryAfter: TimeInterval
  /// When each set (by `key(for:)`) was last looked up and stayed unfilled.
  private var unfilled: [String: Date]

  public init(defaults: UserDefaults? = .standard, retryAfter: Duration = CatalogLookupMemo.defaultRetryAfter) {
    self.defaults = defaults
    self.retryAfter = TimeInterval(retryAfter.components.seconds)
    unfilled = defaults?.dictionary(forKey: SettingsKey.catalogLookupUnfilled) as? [String: Date] ?? [:]
  }

  /// What a lookup for this set should ask for: what it still needs that
  /// `available` covers, less a picture and details while it's resting.
  public func lookupNeeds(for target: any CatalogPictureTarget, available: CatalogNeeds, now: Date = .now) -> CatalogNeeds {
    var needs = target.catalogNeeds.intersection(available)
    if isResting(target.setNumber, now: now) { needs.subtract(Self.covers) }
    return needs
  }

  /// Whether a recent lookup for this number found nothing to fill.
  public func isResting(_ setNumber: String, now: Date = .now) -> Bool {
    guard let tried = unfilled[Self.key(for: setNumber)] else { return false }
    return now.timeIntervalSince(tried) < retryAfter
  }

  /// Sets that need something `available` covers but are resting, for
  /// telling people why they aren't counted.
  public func restingCount(in targets: [any CatalogPictureTarget], available: CatalogNeeds, now: Date = .now) -> Int {
    let covered = available.intersection(Self.covers)
    return targets.count { target in
      !target.catalogNeeds.isDisjoint(with: covered) && isResting(target.setNumber, now: now)
    }
  }

  /// Notes how a lookup went: `stillNeeds` is what the set lacks after it.
  /// A set that still lacks a picture or details rests; one that has them
  /// is forgotten. Entries older than the wait are dropped on the way.
  public func record(_ setNumber: String, stillNeeds: CatalogNeeds, now: Date = .now) {
    let key = Self.key(for: setNumber)
    let before = unfilled
    unfilled[key] = stillNeeds.isDisjoint(with: Self.covers) ? nil : now
    unfilled = unfilled.filter { now.timeIntervalSince($0.value) < retryAfter }
    guard unfilled != before else { return }
    defaults?.set(unfilled, forKey: SettingsKey.catalogLookupUnfilled)
  }

  /// "70708-1" and " 70708-1 " are the same set.
  nonisolated static func key(for setNumber: String) -> String {
    setNumber.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}

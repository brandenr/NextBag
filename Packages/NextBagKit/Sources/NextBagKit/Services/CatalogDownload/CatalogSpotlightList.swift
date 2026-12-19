import Foundation

/// What Spotlight should hold of the whole catalog (issue 46): every
/// catalog set except those the collection owns, which Spotlight already
/// shows once as owned sets. Kept as a file with the catalog list it came
/// from, so a new list or a change in the collection reindexes only what
/// changed, and a set that leaves the collection comes back as a catalog set.
public nonisolated struct CatalogSpotlightList: Codable, Equatable, Sendable {
  /// The catalog file's version (`CatalogSetDownload`).
  public var version: String
  /// When the catalog file was last checked.
  public var checkedAt: Date
  /// Every set in the catalog list.
  public var sets: [CatalogSet]
  /// The set numbers Spotlight holds now.
  public var indexedNumbers: Set<String>

  public init(version: String, checkedAt: Date, sets: [CatalogSet], indexedNumbers: Set<String>) {
    self.version = version
    self.checkedAt = checkedAt
    self.sets = sets
    self.indexedNumbers = indexedNumbers
  }

  /// What to change in Spotlight to go from what it holds to `sets` less the
  /// owned ones.
  public nonisolated struct Changes: Equatable, Sendable {
    public var toIndex: [CatalogSet]
    public var toRemove: [String]

    public var isEmpty: Bool { toIndex.isEmpty && toRemove.isEmpty }
  }

  /// The catalog sets Spotlight should hold: every set the collection doesn't own.
  public static func wanted(from sets: [CatalogSet], owned ownedNumbers: Set<String>) -> [CatalogSet] {
    let owned = Set(ownedNumbers.map(OwnedSetMatcher.normalized).filter { !$0.isEmpty })
    var seen = Set<String>()
    return sets.filter { !owned.contains(OwnedSetMatcher.normalized($0.setNumber)) && seen.insert($0.setNumber).inserted }
  }

  /// The changes from this list (what Spotlight holds) to `newSets` with
  /// `owned` left out. A set is indexed again only when its details
  /// changed, or every wanted set with `reindexingAll`.
  public func changes(to newSets: [CatalogSet], owned: Set<String>, reindexingAll: Bool = false) -> Changes {
    let held = Dictionary(
      sets.filter { indexedNumbers.contains($0.setNumber) }.map { ($0.setNumber, $0) },
      uniquingKeysWith: { first, _ in first }
    )
    let wanted = Self.wanted(from: newSets, owned: owned)
    let wantedNumbers = Set(wanted.map(\.setNumber))
    return Changes(
      toIndex: reindexingAll ? wanted : wanted.filter { held[$0.setNumber] != $0 },
      toRemove: indexedNumbers.filter { !wantedNumbers.contains($0) }.sorted()
    )
  }

  /// The list once `changes` to `newSets` are in Spotlight.
  public func applying(_ changes: Changes, sets newSets: [CatalogSet], version: String, checkedAt: Date) -> CatalogSpotlightList {
    var numbers = indexedNumbers.subtracting(changes.toRemove)
    numbers.formUnion(changes.toIndex.map(\.setNumber))
    return CatalogSpotlightList(version: version, checkedAt: checkedAt, sets: newSets, indexedNumbers: numbers)
  }

  /// Whether a week has passed since the last check.
  public func isDue(now: Date, every interval: TimeInterval = 7 * 24 * 60 * 60) -> Bool {
    now.timeIntervalSince(checkedAt) >= interval
  }
}

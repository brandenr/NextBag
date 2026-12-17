import Foundation

/// The fields the set list sorts and groups by, so the rules can be tested without SwiftData.
public nonisolated protocol SetSortable {
  var setNumber: String { get }
  var name: String { get }
  var theme: String { get }
  var buildProgress: Double { get }
  var kind: SetKind { get }
  /// Where the pieces are kept; searchable.
  var storageSpot: String { get }
  var dateAdded: Date { get }
  var lastWorkedOn: Date? { get }
}

public nonisolated extension SetSortable {
  var storageSpot: String { "" }
  var dateAdded: Date { .distantPast }
  var lastWorkedOn: Date? { nil }
}

public nonisolated enum BuildStatus: String, CaseIterable, Sendable {
  case inProgress = "In progress"
  case notStarted = "Not started"
  case complete = "Rebuilt"

  /// The stage's name, as a section title and on the set's page.
  public var title: String {
    switch self {
    case .inProgress: String(localized: "In progress", bundle: .module)
    case .notStarted: String(localized: "Not started", bundle: .module)
    case .complete: String(localized: "Rebuilt", bundle: .module)
    }
  }

  public init(progress: Double) {
    switch progress {
    case ..<0.005: self = .notStarted
    case 0.995...: self = .complete
    default: self = .inProgress
    }
  }
}

public nonisolated enum SetSortOrder: String, CaseIterable, Identifiable, Sendable {
  case theme
  case progress
  case name
  case setNumber
  case recentlyWorkedOn

  public var id: Self { self }

  public var title: String {
    switch self {
    case .theme: String(localized: "Theme", bundle: .module)
    case .progress: String(localized: "Progress", bundle: .module)
    case .name: String(localized: "Name", bundle: .module)
    case .setNumber: String(localized: "Set number", bundle: .module)
    case .recentlyWorkedOn: String(localized: "Recently worked on", bundle: .module)
    }
  }
}

/// How the collection splits between rebuilds, new builds and sets that
/// were still built. Each count matches the list filter its line opens, so
/// new builds are counted on their own line, not among the rebuilds.
public nonisolated struct CollectionCounts: Equatable, Sendable {
  public var rebuilt = 0
  public var inProgress = 0
  public var notStarted = 0
  public var stillBuilt = 0
  public var newBuilds = 0

  public init(rebuilt: Int = 0, inProgress: Int = 0, notStarted: Int = 0, stillBuilt: Int = 0, newBuilds: Int = 0) {
    self.rebuilt = rebuilt
    self.inProgress = inProgress
    self.notStarted = notStarted
    self.stillBuilt = stillBuilt
    self.newBuilds = newBuilds
  }

  public init(_ items: [some SetSortable]) {
    for item in items {
      if item.kind == .newBuild {
        newBuilds += 1
        continue
      }
      switch SetOrganizer.stage(of: item) {
      case nil: stillBuilt += 1
      case .complete: rebuilt += 1
      case .inProgress: inProgress += 1
      case .notStarted: notStarted += 1
      }
    }
  }

  /// Project sets: the ones that needed rebuilding.
  public var projects: Int { rebuilt + inProgress + notStarted }

  /// "3 rebuilt, 1 in progress", for the collection header.
  public var rebuildSummary: String { String(localized: "\(rebuilt) rebuilt, \(inProgress) in progress", bundle: .module) }

  /// "5 still built", or nil when every set is a project set.
  public var builtSummary: String? { stillBuilt > 0 ? String(localized: "\(stillBuilt) still built", bundle: .module) : nil }

  /// "2 new builds", or nil when there are none.
  public var newBuildSummary: String? {
    newBuilds > 0 ? String(localized: "\(newBuilds) new builds", bundle: .module) : nil
  }
}

public nonisolated struct SetSection<Item>: Identifiable {
  public let title: String
  public let items: [Item]
  public var id: String { title }
}

public nonisolated enum SetOrganizer {
  public static let noTheme = "No theme"

  public static func displayTheme(_ theme: String) -> String {
    let trimmed = theme.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? noTheme : trimmed
  }

  /// Where a project set's rebuild stands; nil for a built set, which has
  /// no rebuild (its saved progress is ignored until it's a project again).
  public static func stage(of item: some SetSortable) -> BuildStatus? {
    item.kind.tracksProgress ? BuildStatus(progress: item.buildProgress) : nil
  }

  /// How many project sets are at the given stage of their rebuild.
  public static func count<Item: SetSortable>(_ items: [Item], status: BuildStatus) -> Int {
    items.count(where: { stage(of: $0) == status })
  }

  /// How many items are of the given kind.
  public static func count<Item: SetSortable>(_ items: [Item], kind: SetKind) -> Int {
    items.count(where: { $0.kind == kind })
  }

  /// The items a list filter keeps.
  public static func filter<Item: SetSortable>(_ items: [Item], by filter: SetKindFilter) -> [Item] {
    filter == .all ? items : items.filter { filter.includes($0.kind) }
  }

  /// The first candidate still in `items`, else the first item. Picks the
  /// set a one-set screen (Duo tented or tabletop) shows; a candidate that
  /// was deleted drops out of `items` and is skipped.
  public static func focus<Item: Equatable>(preferring candidates: Item?..., in items: [Item]) -> Item? {
    candidates.lazy.compactMap { $0 }.first { items.contains($0) } ?? items.first
  }

  public static func matches(_ item: some SetSortable, query: String) -> Bool {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return true }
    return matchesTrimmed(item, query: query)
  }

  /// The items a search keeps. Trims the query once for the whole list
  /// rather than once per item, and skips the work for an empty search.
  public static func search<Item: SetSortable>(_ items: [Item], query: String) -> [Item] {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return items }
    return items.filter { matchesTrimmed($0, query: query) }
  }

  private static func matchesTrimmed(_ item: some SetSortable, query: String) -> Bool {
    item.name.localizedStandardContains(query)
      || item.setNumber.localizedStandardContains(query)
      || item.theme.localizedStandardContains(query)
      || item.storageSpot.localizedStandardContains(query)
  }

  public static func sections<Item: SetSortable>(for items: [Item], order: SetSortOrder) -> [SetSection<Item>] {
    switch order {
    case .theme:
      let grouped = Dictionary(grouping: items) { displayTheme($0.theme) }
      return grouped.keys
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        .map { title in SetSection(title: title, items: grouped[title, default: []].sorted { byName($0, $1) }) }
    case .progress:
      // Rebuild stages first, then the sets that were still built.
      let grouped = Dictionary(grouping: items) { stage(of: $0) }
      let stages: [SetSection<Item>] = BuildStatus.allCases.compactMap { status in
        guard let members = grouped[status], !members.isEmpty else { return nil }
        let sorted = members.sorted {
          $0.buildProgress == $1.buildProgress ? byName($0, $1) : $0.buildProgress > $1.buildProgress
        }
        return SetSection(title: status.title, items: sorted)
      }
      guard let built = grouped[BuildStatus?.none], !built.isEmpty else { return stages }
      return stages + [SetSection(title: SetKind.built.statusTitle, items: built.sorted { byName($0, $1) })]
    case .name:
      return items.isEmpty ? [] : [SetSection(title: String(localized: "All sets", bundle: .module), items: items.sorted { byName($0, $1) })]
    case .setNumber:
      return items.isEmpty ? [] : [SetSection(title: String(localized: "All sets", bundle: .module), items: items.sorted { bySetNumber($0, $1) })]
    case .recentlyWorkedOn:
      return items.isEmpty ? [] : [SetSection(title: String(localized: "Recently worked on", bundle: .module), items: recentlyWorkedOn(items))]
    }
  }

  /// Sets worked on most recently first, as the Recently worked on list and
  /// Siri order them.
  public static func recentlyWorkedOn<Item: SetSortable>(_ items: [Item]) -> [Item] {
    items.sorted { byRecentWork($0, $1) }
  }

  /// When a set was last worked on, or added if it never was.
  public static func lastActivity(of item: some SetSortable) -> Date {
    item.lastWorkedOn ?? item.dateAdded
  }

  /// Newest activity first; ties by name.
  private static func byRecentWork<Item: SetSortable>(_ lhs: Item, _ rhs: Item) -> Bool {
    let left = lastActivity(of: lhs)
    let right = lastActivity(of: rhs)
    return left == right ? byName(lhs, rhs) : left > right
  }

  private static func byName<Item: SetSortable>(_ lhs: Item, _ rhs: Item) -> Bool {
    lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
  }

  /// Numeric-aware order; sets without a number go last.
  private static func bySetNumber<Item: SetSortable>(_ lhs: Item, _ rhs: Item) -> Bool {
    switch (lhs.setNumber.isEmpty, rhs.setNumber.isEmpty) {
    case (true, false): return false
    case (false, true): return true
    case (true, true): return byName(lhs, rhs)
    case (false, false):
      let result = lhs.setNumber.localizedStandardCompare(rhs.setNumber)
      return result == .orderedSame ? byName(lhs, rhs) : result == .orderedAscending
    }
  }
}

/// What the set list shows for one filter, search and order, worked out in
/// one pass. The list, its header, the sort menu and the card grid all read
/// from it, so a redraw (a progress tap, a sync event) filters, searches,
/// sorts and counts the collection once instead of once for each of them.
public nonisolated struct CollectionSnapshot<Item: SetSortable> {
  /// Every set shown in the collection, before the filter and search.
  public let all: [Item]
  /// The sets the filter and search keep, grouped and sorted.
  public let sections: [SetSection<Item>]
  /// How the whole collection splits, for the header.
  public let counts: CollectionCounts
  private let kindCounts: [SetKind: Int]

  public init(_ items: [Item], filter: SetKindFilter, query: String, order: SetSortOrder) {
    all = items
    counts = CollectionCounts(items)
    var kinds: [SetKind: Int] = [:]
    for item in items { kinds[item.kind, default: 0] += 1 }
    kindCounts = kinds
    sections = SetOrganizer.sections(
      for: SetOrganizer.search(SetOrganizer.filter(items, by: filter), query: query),
      order: order
    )
  }

  public var isEmpty: Bool { all.isEmpty }

  /// The shown sets in list order, for the card grid.
  public var orderedItems: [Item] { sections.flatMap(\.items) }

  /// How many sets a filter keeps, for the sort menu ("Built Sets (8)").
  public func count(for filter: SetKindFilter) -> Int {
    filter == .all ? all.count : kindCounts.reduce(0) { $0 + (filter.includes($1.key) ? $1.value : 0) }
  }
}

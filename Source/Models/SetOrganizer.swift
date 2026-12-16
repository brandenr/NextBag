import Foundation

/// The fields the set list sorts and groups by, so the rules can be tested without SwiftData.
protocol SetSortable {
  var setNumber: String { get }
  var name: String { get }
  var theme: String { get }
  var buildProgress: Double { get }
}

enum BuildStatus: String, CaseIterable, Sendable {
  case inProgress = "In progress"
  case notStarted = "Not started"
  case complete = "Rebuilt"

  init(progress: Double) {
    switch progress {
    case ..<0.005: self = .notStarted
    case 0.995...: self = .complete
    default: self = .inProgress
    }
  }
}

enum SetSortOrder: String, CaseIterable, Identifiable, Sendable {
  case theme
  case progress
  case name
  case setNumber

  var id: Self { self }

  var title: String {
    switch self {
    case .theme: "Theme"
    case .progress: "Progress"
    case .name: "Name"
    case .setNumber: "Set number"
    }
  }
}

struct SetSection<Item>: Identifiable {
  let title: String
  let items: [Item]
  var id: String { title }
}

enum SetOrganizer {
  static let noTheme = "No theme"

  static func displayTheme(_ theme: String) -> String {
    let trimmed = theme.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? noTheme : trimmed
  }

  /// How many items are at the given stage of their rebuild.
  static func count<Item: SetSortable>(_ items: [Item], status: BuildStatus) -> Int {
    items.count(where: { BuildStatus(progress: $0.buildProgress) == status })
  }

  /// The first candidate still in `items`, else the first item. Picks the
  /// set a one-set screen (Duo tented or tabletop) shows; a candidate that
  /// was deleted drops out of `items` and is skipped.
  static func focus<Item: Equatable>(preferring candidates: Item?..., in items: [Item]) -> Item? {
    candidates.lazy.compactMap { $0 }.first { items.contains($0) } ?? items.first
  }

  static func matches(_ item: some SetSortable, query: String) -> Bool {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return true }
    return [item.name, item.setNumber, item.theme].contains { $0.localizedStandardContains(query) }
  }

  static func sections<Item: SetSortable>(for items: [Item], order: SetSortOrder) -> [SetSection<Item>] {
    switch order {
    case .theme:
      let grouped = Dictionary(grouping: items) { displayTheme($0.theme) }
      return grouped.keys
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        .map { title in SetSection(title: title, items: grouped[title, default: []].sorted { byName($0, $1) }) }
    case .progress:
      let grouped = Dictionary(grouping: items) { BuildStatus(progress: $0.buildProgress) }
      return BuildStatus.allCases.compactMap { status in
        guard let members = grouped[status], !members.isEmpty else { return nil }
        let sorted = members.sorted {
          $0.buildProgress == $1.buildProgress ? byName($0, $1) : $0.buildProgress > $1.buildProgress
        }
        return SetSection(title: status.rawValue, items: sorted)
      }
    case .name:
      return items.isEmpty ? [] : [SetSection(title: "All sets", items: items.sorted { byName($0, $1) })]
    case .setNumber:
      return items.isEmpty ? [] : [SetSection(title: "All sets", items: items.sorted { bySetNumber($0, $1) })]
    }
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

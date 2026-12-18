import Foundation

/// The fields the wishlist sorts, groups and searches by, so the rules can
/// be tested without SwiftData.
public nonisolated protocol WishlistSortable {
  var setNumber: String { get }
  var name: String { get }
  var theme: String { get }
  var note: String { get }
  var priority: WishlistPriority { get }
  var dateAdded: Date { get }
  /// Nil until a price lookup (issue 28) fills it in.
  var retailPrice: Double? { get }
}

public nonisolated enum WishlistSortOrder: String, CaseIterable, Identifiable, Sendable {
  case priority
  case theme
  case dateAdded
  case price

  public var id: Self { self }

  public var title: String {
    switch self {
    case .priority: String(localized: "Priority", bundle: .module)
    case .theme: String(localized: "Theme", bundle: .module)
    case .dateAdded: String(localized: "Date added", bundle: .module)
    case .price: String(localized: "Price", bundle: .module)
    }
  }

  /// The orders worth offering: by price only once some set has one.
  public static func available(hasPrices: Bool) -> [WishlistSortOrder] {
    hasPrices ? allCases : allCases.filter { $0 != .price }
  }
}

/// Sorting, grouping and search for the wishlist, kept out of the views like
/// `SetOrganizer` is for the collection.
public nonisolated enum WishlistOrganizer {
  /// Whether any item has a price, so sorting by price means something.
  public static func hasPrices(_ items: [some WishlistSortable]) -> Bool {
    items.contains { $0.retailPrice != nil }
  }

  /// The items a search keeps: name, number, theme or note.
  public static func search<Item: WishlistSortable>(_ items: [Item], query: String) -> [Item] {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return items }
    return items.filter { item in
      item.name.localizedStandardContains(query)
        || item.setNumber.localizedStandardContains(query)
        || item.theme.localizedStandardContains(query)
        || item.note.localizedStandardContains(query)
    }
  }

  /// The items grouped and sorted for the list. Asking for the price order
  /// with no prices known falls back to priority, so a saved choice never
  /// shows one block of unpriced sets.
  public static func sections<Item: WishlistSortable>(for items: [Item], order: WishlistSortOrder) -> [SetSection<Item>] {
    guard !items.isEmpty else { return [] }
    switch order {
    case .priority:
      let grouped = Dictionary(grouping: items, by: \.priority)
      return WishlistPriority.allCases.reversed().compactMap { priority in
        guard let members = grouped[priority], !members.isEmpty else { return nil }
        return SetSection(title: priority.title, items: members.sorted { byName($0, $1) })
      }
    case .theme:
      let grouped = Dictionary(grouping: items) { SetOrganizer.displayTheme($0.theme) }
      return grouped.keys
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        .map { title in SetSection(title: title, items: grouped[title, default: []].sorted { byPriority($0, $1) }) }
    case .dateAdded:
      let sorted = items.sorted { $0.dateAdded == $1.dateAdded ? byName($0, $1) : $0.dateAdded > $1.dateAdded }
      return [SetSection(title: String(localized: "Newest first", bundle: .module), items: sorted)]
    case .price:
      guard hasPrices(items) else { return sections(for: items, order: .priority) }
      return [SetSection(title: String(localized: "Lowest price first", bundle: .module), items: items.sorted { byPrice($0, $1) })]
    }
  }

  /// Highest priority first; ties by name.
  private static func byPriority<Item: WishlistSortable>(_ lhs: Item, _ rhs: Item) -> Bool {
    lhs.priority == rhs.priority ? byName(lhs, rhs) : lhs.priority > rhs.priority
  }

  /// Cheapest first, sets without a price last; ties by name.
  private static func byPrice<Item: WishlistSortable>(_ lhs: Item, _ rhs: Item) -> Bool {
    switch (lhs.retailPrice, rhs.retailPrice) {
    case let (left?, right?) where left != right: left < right
    case (.some, nil): true
    case (nil, .some): false
    default: byName(lhs, rhs)
    }
  }

  private static func byName<Item: WishlistSortable>(_ lhs: Item, _ rhs: Item) -> Bool {
    lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
  }
}

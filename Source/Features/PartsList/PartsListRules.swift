import Foundation
import NextBagKit

/// The groups a set's parts list is shown in, in this order.
nonisolated enum PartsListGroupKind: String, CaseIterable, Identifiable, Hashable, Sendable {
  /// Plain bricks, plates, tiles and every other unprinted piece.
  case regular
  case stickers
  case printed

  var id: Self { self }

  var title: String {
    switch self {
    case .regular: String(localized: "Parts")
    case .stickers: String(localized: "Stickers")
    case .printed: String(localized: "Printed parts")
    }
  }

  /// Minifigure pieces and anything the catalog can't place count as regular parts.
  init(_ kind: CatalogPart.Kind) {
    switch kind {
    case .sticker: self = .stickers
    case .printed: self = .printed
    case .brick, .minifigure, .other: self = .regular
    }
  }
}

/// One line of the parts list: a part in one color, keyed the way
/// `MissingParts` stores it.
nonisolated struct PartsListLine: Identifiable, Hashable, Sendable {
  var part: CatalogPart

  var key: MissingParts.Key { MissingParts.Key(partNumber: part.partNumber, color: part.color) }
  var id: MissingParts.Key { key }
}

/// The lines of one group, ready to show.
nonisolated struct PartsListGroup: Identifiable, Hashable, Sendable {
  var kind: PartsListGroupKind
  var lines: [PartsListLine]

  var id: PartsListGroupKind { kind }
  /// How many pieces the group's lines hold in all.
  var pieceCount: Int { lines.reduce(0) { $0 + $1.part.quantity } }
}

/// Grouping, filtering and counting for a set's parts list. Pure, so it is
/// tested without a catalog or a store.
nonisolated struct PartsListRules {
  /// Joins lines for the same part in the same color, adding up their
  /// quantities, since missing pieces are counted per part and color.
  /// Keeps the first line's details and the order lines first appear in.
  static func merged(_ parts: [CatalogPart]) -> [CatalogPart] {
    var byKey: [MissingParts.Key: CatalogPart] = [:]
    var order: [MissingParts.Key] = []
    for part in parts {
      let key = PartsListLine(part: part).key
      guard !key.partNumber.isEmpty else { continue }
      if var existing = byKey[key] {
        existing.quantity += max(part.quantity, 0)
        byKey[key] = existing
      } else {
        var first = part
        first.quantity = max(part.quantity, 0)
        byKey[key] = first
        order.append(key)
      }
    }
    return order.compactMap { byKey[$0] }
  }

  /// The parts in their groups (regular parts, then stickers, then printed
  /// parts), each sorted by color and then name. Groups with no lines are
  /// left out. With `missingOnly`, only lines marked missing are kept.
  static func groups(for parts: [CatalogPart], missing: MissingParts, missingOnly: Bool) -> [PartsListGroup] {
    let lines = merged(parts)
      .map(PartsListLine.init(part:))
      .filter { !missingOnly || missing.count(for: $0.key) > 0 }
    let byKind = Dictionary(grouping: lines) { PartsListGroupKind($0.part.kind) }
    return PartsListGroupKind.allCases.compactMap { kind in
      guard let kindLines = byKind[kind], !kindLines.isEmpty else { return nil }
      return PartsListGroup(kind: kind, lines: kindLines.sorted(by: Self.inShowingOrder))
    }
  }

  /// Color first, so pieces of one color sit together like a sorted tray,
  /// then name, then part number for a stable order.
  static func inShowingOrder(_ lhs: PartsListLine, _ rhs: PartsListLine) -> Bool {
    let lhsColor = lhs.key.color, rhsColor = rhs.key.color
    if lhsColor != rhsColor {
      // Lines with no color go last.
      if lhsColor.isEmpty { return false }
      if rhsColor.isEmpty { return true }
      return lhsColor.localizedStandardCompare(rhsColor) == .orderedAscending
    }
    let names = lhs.part.name.localizedStandardCompare(rhs.part.name)
    if names != .orderedSame { return names == .orderedAscending }
    return lhs.key.partNumber < rhs.key.partNumber
  }

  /// A missing count kept between none and how many the set has.
  static func clamped(_ count: Int, quantity: Int) -> Int {
    min(max(count, 0), max(quantity, 0))
  }

  /// How many of each part and color the set has, for `MissingParts.limited(to:)`.
  static func quantities(_ parts: [CatalogPart]) -> [MissingParts.Key: Int] {
    Dictionary(merged(parts).map { (PartsListLine(part: $0).key, $0.quantity) }, uniquingKeysWith: +)
  }

  /// How many pieces the parts list holds in all.
  static func totalPieces(in parts: [CatalogPart]) -> Int {
    merged(parts).reduce(0) { $0 + $1.quantity }
  }

  /// Pieces marked missing that are on this parts list, each capped at the
  /// quantity the set has.
  static func missingPieces(in parts: [CatalogPart], missing: MissingParts) -> Int {
    missing.limited(to: quantities(parts)).totalPieces
  }

  /// The summary line over the list, such as "3 pieces missing".
  static func summary(missingPieces: Int) -> String {
    switch missingPieces {
    case ...0: String(localized: "No pieces missing")
    default: String(localized: "\(missingPieces) pieces missing")
    }
  }

  /// Rebrickable's color hex ("C91A09") as 0xRRGGBB, for a color swatch.
  static func rgb(fromHex hex: String?) -> UInt32? {
    guard var text = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
    if text.hasPrefix("#") { text.removeFirst() }
    guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
    return value
  }
}

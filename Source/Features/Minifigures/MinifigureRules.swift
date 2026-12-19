import Foundation
import NextBagKit

/// Counting for a set's minifigures, kept out of the views so it's tested.
nonisolated enum MinifigureRules {
  /// How many figures come with the set in all.
  static func totalFigures(in figures: [CatalogMinifigure]) -> Int {
    figures.reduce(0) { $0 + max($1.quantity, 0) }
  }

  /// How many of the set's figures are marked missing, each capped at how
  /// many the set has. Marks for figures the list doesn't have don't count.
  static func missingFigures(in figures: [CatalogMinifigure], missing: MissingMinifigures) -> Int {
    figures.reduce(0) { $0 + clamped(missing.count(for: $1.figureNumber), quantity: $1.quantity) }
  }

  /// A missing count kept between none and how many the set has.
  static func clamped(_ count: Int, quantity: Int) -> Int {
    min(max(count, 0), max(quantity, 0))
  }

  /// "Every minifigure is here" or "2 minifigures missing".
  static func summary(missingFigures: Int) -> String {
    missingFigures > 0
      ? String(localized: "\(missingFigures) minifigures missing")
      : String(localized: "Every minifigure is here")
  }
}

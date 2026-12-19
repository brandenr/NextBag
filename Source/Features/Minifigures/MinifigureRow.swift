import NextBagKit
import SwiftUI

/// One minifigure: its picture, name, number and how many come with the
/// set, and, when the list marks missing figures, how many are missing.
struct MinifigureRow: View {
  let figure: CatalogMinifigure
  /// Nil for a read-only list, which has no missing counts.
  let missing: Int?
  let onChange: ((Int) -> Void)?

  var body: some View {
    HStack(spacing: 12) {
      CatalogThumbnail(url: figure.imageURL, placeholder: "person.crop.square", edge: 44)

      VStack(alignment: .leading, spacing: 3) {
        Text(figure.name)
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        Text("\(figure.quantity) in the set · \(figure.figureNumber)")
          .font(.caption)
          .foregroundStyle(BrickPalette.inkSecondary)
          .lineLimit(1)
      }
      .accessibilityElement(children: .combine)

      Spacer(minLength: 0)

      if let missing, let onChange {
        MissingCountControl(count: missing, quantity: figure.quantity, onChange: onChange)
      }
    }
    .padding(.vertical, 2)
  }
}

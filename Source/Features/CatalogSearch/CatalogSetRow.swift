import NextBagKit
import SwiftUI

/// One catalog set in search results: its picture, name, number, year,
/// pieces and theme, and whether the collection has it.
struct CatalogSetRow: View {
  let set: CatalogSet
  let isOwned: Bool
  let showsChevron: Bool

  private var details: String {
    var parts = ["#\(SetDetailsDraft.cleanedSetNumber(set.setNumber))"]
    if let year = set.year { parts.append(String(year)) }
    if let pieces = set.pieceCount { parts.append(String(localized: "\(pieces) pieces")) }
    return parts.joined(separator: " · ")
  }

  var body: some View {
    HStack(spacing: 12) {
      CatalogThumbnail(url: set.imageURL)

      VStack(alignment: .leading, spacing: 4) {
        Text(set.name)
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        Text(details)
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(BrickPalette.inkSecondary)
        if isOwned || !set.theme.isEmpty {
          HStack(spacing: 6) {
            if !set.theme.isEmpty {
              BrickTag(theme: set.theme)
            }
            if isOwned {
              BrickTag("In your sets", color: .yellow)
            }
          }
        }
      }
      Spacer(minLength: 0)
      if showsChevron {
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(BrickPalette.inkSecondary)
          .accessibilityHidden(true)
      }
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}

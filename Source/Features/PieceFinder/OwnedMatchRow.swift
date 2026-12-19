import NextBagKit
import SwiftUI

/// One owned set that has the piece: its picture, name, number and theme.
struct OwnedMatchRow: View {
  let set: LegoSet
  let match: OwnedPieceMatch
  let showsChevron: Bool

  private var why: String {
    guard let piece = match.matchedPieces.first else { return String(localized: "Has this piece") }
    return String(localized: "Has \(piece)")
  }

  var body: some View {
    HStack(spacing: 12) {
      SetThumbnail(set: set)

      VStack(alignment: .leading, spacing: 4) {
        Text(set.name.isEmpty ? "Untitled set" : set.name)
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        HStack(spacing: 6) {
          Text("#\(set.setNumber)")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(BrickPalette.inkSecondary)
          if !set.theme.isEmpty {
            BrickTag(theme: set.theme)
          }
        }
        Text(why)
          .font(.caption)
          .foregroundStyle(BrickPalette.inkSecondary)
          .lineLimit(2)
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

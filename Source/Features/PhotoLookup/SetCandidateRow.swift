import NextBagKit
import SwiftUI

/// One set a photo could be from: its picture, name, number, why it
/// matched and whether the collection has it. Used by Photo Lookup in the
/// add sheet and by the photo matches page.
struct SetCandidateRow: View {
  let candidate: SetCandidate
  var isSelected = false
  var showsChevron = false

  private var why: String {
    if candidate.matchedWholeSet { return String(localized: "Looks like the whole set") }
    if let guess = candidate.matchedPieces.first { return String(localized: "Has \(guess)") }
    return String(localized: "Has this piece")
  }

  var body: some View {
    HStack(spacing: 12) {
      CatalogThumbnail(url: candidate.set.imageURL)

      VStack(alignment: .leading, spacing: 3) {
        Text(candidate.set.name)
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        Text(candidate.set.detailLine)
          .font(.caption)
          .foregroundStyle(BrickPalette.inkSecondary)
        HStack(spacing: 6) {
          Text(why)
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
          if candidate.isOwned {
            BrickTag("In your sets", color: .yellow)
          }
        }
      }
      Spacer(minLength: 0)
      if isSelected {
        Image(systemName: "checkmark.circle.fill")
          .font(.title3)
          .foregroundStyle(BrickColor.green.fill)
          .accessibilityLabel("Picked")
      }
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

import NextBagKit
import SwiftUI

/// The "start from a photo" part of the add-set form: take or choose a photo
/// of pieces, then pick the set they're from to fill in the form.
struct PhotoLookupSection: View {
  let lookup: PhotoSetLookup
  /// The set number now in the form, to mark the picked candidate.
  let selectedSetNumber: String
  @Binding var keepsPhoto: Bool
  /// The form's photo input. The form loads its photos and shows the
  /// camera (`.photoInput`), not this section, because a full-screen view
  /// presented from inside a form row closes as soon as the row redraws.
  let photoInput: PhotoInput
  var onPick: (SetCandidate) -> Void

  var body: some View {
    Section {
      switch lookup.phase {
      case .idle:
        Text("Photograph a piece or two, like a printed tile or a sticker, and pick the set it came from.")
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
        photoButtons
      case .looking:
        HStack(spacing: 14) {
          BrickBuildingIndicator()
          Text("Looking at your pieces…")
            .font(.brick(.subheadline, weight: .semibold))
            .foregroundStyle(BrickPalette.ink)
        }
        .padding(.vertical, 6)
      case .finished:
        results
        photoButtons
      }
      if photoInput.loadFailed {
        Text("That photo couldn't be loaded.")
          .font(.footnote)
          .foregroundStyle(BrickPalette.danger)
      }
    } header: {
      Text("Start from a photo")
    }
    .multilineTextAlignment(.leading)
  }

  private var photoButtons: some View {
    PhotoSourceButtons(input: photoInput, libraryTitle: lookup.phase == .idle ? "Choose Photo" : "Another Photo")
      .disabled(lookup.phase == .looking)
    .padding(.vertical, 4)
  }

  @ViewBuilder
  private var results: some View {
    if !lookup.spottedPieces.isEmpty {
      LabeledContent("Looks like") {
        Text(lookup.spottedPieces.map(\.name).joined(separator: " or "))
          .multilineTextAlignment(.trailing)
      }
      .font(.callout)
    }
    if let message = lookup.message {
      Text(message)
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      if lookup.needsCatalogKey {
        NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
      }
    }
    ForEach(lookup.candidates) { candidate in
      Button { onPick(candidate) } label: {
        CandidateRow(
          candidate: candidate,
          isSelected: Self.sameSet(candidate.set.setNumber, selectedSetNumber)
        )
      }
      .buttonStyle(.plain)
    }
    if lookup.photoData != nil, !lookup.candidates.isEmpty {
      Toggle("Keep the photo with the set", isOn: $keepsPhoto)
    }
  }

  static func sameSet(_ lhs: String, _ rhs: String) -> Bool {
    !rhs.isEmpty && OwnedSetMatcher.normalized(lhs) == OwnedSetMatcher.normalized(rhs)
  }
}

private struct CandidateRow: View {
  let candidate: SetCandidate
  let isSelected: Bool

  private var details: String {
    var parts = ["#\(SetDetailsDraft.cleanedSetNumber(candidate.set.setNumber))"]
    if !candidate.set.theme.isEmpty { parts.append(candidate.set.theme) }
    if let year = candidate.set.year { parts.append(String(year)) }
    return parts.joined(separator: " · ")
  }

  private var why: String {
    if candidate.matchedWholeSet { return String(localized: "Looks like the whole set") }
    if let guess = candidate.matchedPieces.first { return String(localized: "Has \(guess)") }
    return String(localized: "Has this piece")
  }

  var body: some View {
    HStack(spacing: 12) {
      AsyncImage(url: candidate.set.imageURL) { image in
        image.resizable().aspectRatio(contentMode: .fit)
      } placeholder: {
        Image(systemName: "shippingbox")
          .foregroundStyle(BrickPalette.inkSecondary)
      }
      .frame(width: 56, height: 56)
      .background(BrickPalette.tile, in: .rect(cornerRadius: 6))
      .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 3) {
        Text(candidate.set.name)
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        Text(details)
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
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}

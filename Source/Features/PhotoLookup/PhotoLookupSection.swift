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
        SetCandidateRow(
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

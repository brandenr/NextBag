import PhotosUI
import SwiftUI

/// The "start from a photo" part of the add-set form: take or choose a photo
/// of pieces, then pick the set they're from to fill in the form.
struct PhotoLookupSection: View {
  let lookup: PhotoSetLookup
  /// The set number now in the form, to mark the picked candidate.
  let selectedSetNumber: String
  @Binding var keepsPhoto: Bool
  var onPhoto: (Data) -> Void
  var onPick: (SetCandidate) -> Void

  @State private var pickerItem: PhotosPickerItem?
  @State private var isShowingCamera = false
  @State private var loadFailed = false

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
      if loadFailed {
        Text("That photo couldn't be loaded.")
          .font(.footnote)
          .foregroundStyle(BrickPalette.danger)
      }
    } header: {
      Text("Start from a photo")
    }
    .multilineTextAlignment(.leading)
    .onChange(of: pickerItem) { _, item in
      guard let item else { return }
      Task { await load(item) }
    }
    #if os(iOS)
    .fullScreenCover(isPresented: $isShowingCamera) {
      CameraPicker { data in onPhoto(data) }
        .ignoresSafeArea()
    }
    #endif
  }

  private var photoButtons: some View {
    HStack(spacing: 12) {
      #if os(iOS)
      if CameraPicker.isAvailable {
        Button("Take Photo", systemImage: "camera") { isShowingCamera = true }
          .buttonStyle(.brick(.blue))
      }
      #endif
      PhotosPicker(selection: $pickerItem, matching: .images) {
        Label(lookup.phase == .idle ? "Choose Photo" : "Another Photo", systemImage: "photo")
      }
      .buttonStyle(.brick(.yellow))
    }
    .disabled(lookup.phase == .looking)
    .padding(.vertical, 4)
  }

  @ViewBuilder
  private var results: some View {
    if !lookup.spottedPieces.isEmpty {
      LabeledContent("Spotted") {
        Text(lookup.spottedPieces.map(\.name).joined(separator: ", "))
          .multilineTextAlignment(.trailing)
      }
      .font(.callout)
    }
    if let message = lookup.message {
      Text(message)
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      if lookup.needsCatalogKey {
        NavigationLink("Add Rebrickable Key") { RebrickableKeyForm() }
      }
    }
    ForEach(lookup.candidates) { candidate in
      Button { onPick(candidate) } label: {
        CandidateRow(
          candidate: candidate,
          piecesLookedUp: lookup.spottedPieces.count,
          isSelected: Self.sameSet(candidate.set.setNumber, selectedSetNumber)
        )
      }
      .buttonStyle(.plain)
    }
    if lookup.photoData != nil, !lookup.candidates.isEmpty {
      Toggle("Keep the photo with the set", isOn: $keepsPhoto)
    }
  }

  private func load(_ item: PhotosPickerItem) async {
    pickerItem = nil
    loadFailed = false
    if let data = try? await item.loadTransferable(type: Data.self) {
      onPhoto(data)
    } else {
      loadFailed = true
    }
  }

  static func sameSet(_ lhs: String, _ rhs: String) -> Bool {
    !rhs.isEmpty && OwnedSetMatcher.normalized(lhs) == OwnedSetMatcher.normalized(rhs)
  }
}

private struct CandidateRow: View {
  let candidate: SetCandidate
  let piecesLookedUp: Int
  let isSelected: Bool

  private var details: String {
    var parts = ["#\(SetDetailsDraft.cleanedSetNumber(candidate.set.setNumber))"]
    if !candidate.set.theme.isEmpty { parts.append(candidate.set.theme) }
    if let year = candidate.set.year { parts.append(String(year)) }
    return parts.joined(separator: " · ")
  }

  private var why: String {
    if candidate.matchedWholeSet { return "Looks like the whole set" }
    let count = candidate.matchedPieces.count
    if piecesLookedUp > 1 { return "Has \(count) of the \(piecesLookedUp) pieces" }
    return "Has this piece"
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

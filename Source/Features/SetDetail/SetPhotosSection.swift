import NextBagKit
import SwiftUI

/// The set page's photos: a grid of tiles (tap for full size, context menu
/// for the cover and delete) and Add Photos. The page owns the photo input
/// and what happens to each photo.
struct SetPhotosSection: View {
  let set: LegoSet
  /// Newest first, leaving out photos waiting to be deleted.
  let photos: [SetPhoto]
  let input: PhotoInput
  let error: String?
  /// Counts saved batches, so each one sets off a brick burst.
  let saves: Int
  var onOpen: (SetPhoto) -> Void
  var onToggleCover: (SetPhoto) -> Void
  var onDelete: (SetPhoto) -> Void

  private static let photoEdge: CGFloat = 110

  var body: some View {
    Section {
      if photos.isEmpty {
        Text("No photos yet.")
          .foregroundStyle(BrickPalette.inkSecondary)
      } else {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.photoEdge), spacing: 8)], spacing: 8) {
          ForEach(photos) { photo in
            tile(photo)
          }
        }
      }
      HStack(spacing: 14) {
        PhotoLibraryButton(input: input, title: "Add Photos", systemImage: "photo.badge.plus")
          .buttonStyle(.brick(.blue))
          .disabled(input.isLoading)
          .brickBurst(trigger: saves)
        if input.isLoading {
          BrickBuildingIndicator()
        }
      }
      .padding(.vertical, 4)
      if let error {
        Text(error)
          .foregroundStyle(BrickPalette.danger)
          .font(.footnote)
      }
    } header: {
      Text("Photos")
    } footer: {
      if !photos.isEmpty {
        Text("Tap a photo to see it full size, or to make it the set's cover.")
      }
    }
  }

  private func tile(_ photo: SetPhoto) -> some View {
    // Plain style, so a tap opens only this photo: buttons sharing a form
    // row with the default style all fire together.
    Button { onOpen(photo) } label: {
      SetPhotoImage(photo: photo, thumbnailEdge: Self.photoEdge)
        .frame(width: Self.photoEdge, height: Self.photoEdge)
        .overlay(alignment: .topLeading) {
          if set.isChosenCover(photo) {
            BrickTag("Cover", color: .yellow)
              .padding(6)
              .accessibilityHidden(true)
          }
        }
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows the photo full size")
    .contextMenu {
      let isCover = set.isChosenCover(photo)
      Button(isCover ? "Stop Using as Cover" : "Use as Cover", systemImage: isCover ? "star.slash" : "star") {
        onToggleCover(photo)
      }
      Button("Delete Photo", systemImage: "trash", role: .destructive) { onDelete(photo) }
    }
  }
}

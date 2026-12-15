import SwiftUI

/// A stored set photo, decoded once per photo rather than on every redraw,
/// since progress taps redraw the screens around it while bricks animate.
/// Use it anywhere a `SetPhoto` is shown.
struct SetPhotoImage: View {
  let photo: SetPhoto
  /// `.fill` crops to the frame; `.fit` shows the whole photo.
  var contentMode: ContentMode = .fill
  @State private var image: Image?
  @State private var failed = false

  var body: some View {
    Group {
      if let image {
        image
          .resizable()
          .aspectRatio(contentMode: contentMode)
      } else if failed {
        Image(systemName: "photo")
          .foregroundStyle(BrickPalette.inkSecondary)
      } else {
        Color.clear
      }
    }
    .clipShape(.rect(cornerRadius: BrickMetrics.cornerRadius))
    .accessibilityLabel(photo.caption.isEmpty ? "Set photo" : photo.caption)
    .task(id: photo.persistentModelID) {
      image = Image(data: photo.imageData)
      failed = image == nil
    }
  }
}

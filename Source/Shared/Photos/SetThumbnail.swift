import NextBagKit
import SwiftData
import SwiftUI

/// The small picture on a set's card: the user's newest photo of it, else
/// the catalog's picture, else a brick in the theme's color.
struct SetThumbnail: View {
  let set: LegoSet
  /// Grows with Dynamic Type, within reason.
  @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 56
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var edge: CGFloat { min(size, 96) }

  var body: some View {
    let cover = set.coverPhoto
    ZStack {
      if let cover {
        // A catalog picture is a product shot on white: show all of it.
        // The user's own photos fill the square.
        SetPhotoImage(photo: cover, contentMode: cover.role == .catalog ? .fit : .fill, thumbnailEdge: edge)
          .background(BrickPalette.socket, in: .rect(cornerRadius: BrickMetrics.cornerRadius))
          .transition(.opacity)
      } else {
        placeholder
          .transition(.opacity)
      }
    }
    .frame(width: edge, height: edge)
    .animation(reduceMotion ? nil : BrickMotion.fade, value: cover?.persistentModelID)
    // The row reads the set's name; the picture adds nothing for VoiceOver.
    .accessibilityHidden(true)
  }

  private var placeholder: some View {
    let color = BrickColor.forTheme(set.theme)
    return BrickSurface(color: color, studCount: 2, cornerRadius: BrickMetrics.cornerRadius - 2)
      .overlay {
        Image(systemName: "shippingbox.fill")
          .font(.system(size: edge * 0.32, weight: .bold))
          .foregroundStyle(color.label)
          .padding(.top, BrickMetrics.studHeight)
          .padding(.bottom, BrickMetrics.sideDepth)
      }
  }
}

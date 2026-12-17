import SwiftUI

/// A catalog's picture of a set or part, loaded from its web address, with
/// a symbol while it loads or when there's none. Rows read the item's name,
/// so the picture is hidden from VoiceOver.
struct CatalogThumbnail: View {
  let url: URL?
  /// The symbol shown until the picture arrives.
  var placeholder = "shippingbox"
  var edge: CGFloat = 56

  var body: some View {
    AsyncImage(url: url) { image in
      // Catalog pictures are product shots on white: show all of it.
      image.resizable().aspectRatio(contentMode: .fit)
    } placeholder: {
      Image(systemName: placeholder)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
    .frame(width: edge, height: edge)
    .background(BrickPalette.tile, in: .rect(cornerRadius: 6))
    .accessibilityHidden(true)
  }
}

import CoreGraphics
import SwiftData
import SwiftUI

/// A stored set photo, decoded once per photo rather than on every redraw,
/// since progress taps redraw the screens around it while bricks animate.
/// Use it anywhere a `SetPhoto` is shown.
struct SetPhotoImage: View {
  let photo: SetPhoto
  /// `.fill` crops to the frame; `.fit` shows the whole photo.
  var contentMode: ContentMode = .fill
  /// For small, repeated views such as list thumbnails: decode only this
  /// many points along the longest edge, off the main actor, and keep the
  /// result in a shared cache so scrolling back doesn't decode it again.
  /// Nil decodes the whole photo, still off the main actor.
  var thumbnailEdge: CGFloat?
  @Environment(\.displayScale) private var displayScale
  @State private var image: Image?
  @State private var failed = false

  var body: some View {
    // Color.clear takes exactly the size the caller's frame offers, and the
    // photo sits in an overlay clipped to it, so a filled photo can't spill
    // past that frame onto neighbors.
    Color.clear
      .overlay {
        if let image {
          image
            .resizable()
            .aspectRatio(contentMode: contentMode)
        } else if failed {
          Image(systemName: "photo")
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      .clipShape(.rect(cornerRadius: BrickMetrics.cornerRadius))
    .accessibilityLabel(photo.caption.isEmpty ? "Set photo" : photo.caption)
    // Keyed by the pixel size too, so a new text size or a display with
    // another scale decodes again instead of stretching the old bitmap.
    .task(id: LoadKey(photo: photo.persistentModelID, edge: pixelEdge)) {
      let loaded: Image?
      if let pixelEdge {
        loaded = await thumbnail(edge: pixelEdge)
      } else {
        loaded = await fullSize()
      }
      // A newer photo or size replaced this task while it decoded.
      guard !Task.isCancelled else { return }
      image = loaded
      failed = loaded == nil
    }
  }

  private var pixelEdge: Int? {
    thumbnailEdge.map { Int(($0 * displayScale).rounded(.up)) }
  }

  private struct LoadKey: Hashable {
    var photo: PersistentIdentifier
    var edge: Int?
  }

  private func thumbnail(edge: Int) async -> Image? {
    let key = PhotoThumbnailCache.Key(photo: photo.persistentModelID, edge: edge)
    let decoded: DecodedImage
    if let cached = PhotoThumbnailCache.shared[key] {
      decoded = cached
    } else {
      guard let fresh = await Self.decode(photo.imageData, edge: edge) else { return nil }
      PhotoThumbnailCache.shared[key] = fresh
      decoded = fresh
    }
    return Image(decorative: decoded.cgImage, scale: displayScale)
  }

  /// The whole photo, decoded off the main actor: a large photo took long
  /// enough to decode that the screen stalled as it opened. Photos are
  /// stored at most `storageEdge` across, so this decodes them in full.
  private func fullSize() async -> Image? {
    guard let decoded = await Self.decode(photo.imageData, edge: ImageDownscaler.storageEdge) else { return nil }
    return Image(decorative: decoded.cgImage, scale: displayScale)
  }

  @concurrent
  nonisolated private static func decode(_ data: Data, edge: Int) async -> DecodedImage? {
    ImageDownscaler.image(from: data, maxEdge: edge).map(DecodedImage.init)
  }
}

/// A decoded image handed from the decoding task to the main actor. A
/// `CGImage` can't change once made, so sharing one across threads is safe.
final class DecodedImage: @unchecked Sendable {
  let cgImage: CGImage

  init(_ cgImage: CGImage) {
    self.cgImage = cgImage
  }
}

/// Small decoded photos for list rows. A photo's bytes never change after
/// it's saved, so its ID and size are enough to find it again.
@MainActor
final class PhotoThumbnailCache {
  struct Key: Hashable {
    var photo: PersistentIdentifier
    var edge: Int
  }

  static let shared = PhotoThumbnailCache()

  /// A few hundred thumbnails about 200 px across stay within a few tens of MB.
  private let limit = 300
  private var images: [Key: DecodedImage] = [:]

  subscript(key: Key) -> DecodedImage? {
    get { images[key] }
    set {
      if images[key] == nil, images.count >= limit { images.removeAll(keepingCapacity: true) }
      images[key] = newValue
    }
  }
}

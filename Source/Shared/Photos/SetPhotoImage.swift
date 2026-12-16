import CoreGraphics
import Foundation
import NextBagKit
import SwiftData
import SwiftUI

/// A stored set photo, decoded once per photo rather than on every redraw,
/// since progress taps redraw the screens around it while bricks animate.
/// Use it anywhere a `SetPhoto` is shown.
struct SetPhotoImage: View {
  let photo: SetPhoto
  /// `.fill` crops to the frame; `.fit` shows the whole photo.
  var contentMode: ContentMode = .fill
  /// See `StoredImage.thumbnailEdge`.
  var thumbnailEdge: CGFloat?

  var body: some View {
    StoredImage(id: photo.persistentModelID, contentMode: contentMode, thumbnailEdge: thumbnailEdge) {
      photo.imageData
    }
    .accessibilityLabel(photo.caption.isEmpty ? String(localized: "Set photo") : photo.caption)
  }
}

/// Image bytes kept in the store (a set photo, a build log photo), decoded
/// off the main actor so a large photo doesn't stall the screen, and never
/// on a redraw. Thumbnails go in a shared cache keyed by the record and size.
struct StoredImage: View {
  /// The record the bytes belong to. Stored bytes never change after they're
  /// saved, so this and the size are enough to find a decoded copy again.
  let id: PersistentIdentifier
  var contentMode: ContentMode = .fill
  /// For small, repeated views such as list thumbnails: decode only this
  /// many points along the longest edge, and keep the result in the shared
  /// cache so scrolling back doesn't decode it again. Nil decodes the whole
  /// image, still off the main actor.
  var thumbnailEdge: CGFloat?
  var cornerRadius: CGFloat = BrickMetrics.cornerRadius
  /// Reads the bytes. Called only when nothing is cached, because reading
  /// bytes kept outside the database file means a trip to disk.
  let data: () -> Data?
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
      .clipShape(.rect(cornerRadius: cornerRadius))
      // Keyed by the pixel size too, so a new text size or a display with
      // another scale decodes again instead of stretching the old bitmap.
      .task(id: LoadKey(id: id, edge: pixelEdge)) {
        let loaded = await load()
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
    var id: PersistentIdentifier
    var edge: Int?
  }

  private func load() async -> Image? {
    // Photos are stored at most `storageEdge` across, so that edge decodes
    // a full-size photo in full.
    let edge = pixelEdge ?? ImageDownscaler.storageEdge
    let key = PhotoThumbnailCache.Key(photo: id, edge: edge)
    let cache = pixelEdge == nil ? nil : PhotoThumbnailCache.shared
    let decoded: DecodedImage
    if let cached = cache?[key] {
      decoded = cached
    } else {
      guard let bytes = data(), let fresh = await Self.decode(bytes, edge: edge) else { return nil }
      cache?[key] = fresh
      decoded = fresh
    }
    return Image(decorative: decoded.cgImage, scale: displayScale)
  }

  @concurrent
  nonisolated private static func decode(_ data: Data, edge: Int) async -> DecodedImage? {
    ImageDownscaler.image(from: data, maxEdge: edge).map(DecodedImage.init)
  }
}

/// A decoded image handed from the decoding task to the main actor.
/// `CGImage` is immutable and `Sendable`, so this is too.
nonisolated struct DecodedImage: Sendable {
  let cgImage: CGImage

  init(_ cgImage: CGImage) {
    self.cgImage = cgImage
  }

  /// About how much memory the bitmap takes.
  var byteCount: Int { cgImage.bytesPerRow * cgImage.height }
}

/// Small decoded photos for list rows and photo grids. Counts the bytes
/// each bitmap takes and lets the system drop the oldest under memory
/// pressure, rather than throwing every thumbnail away when it fills up and
/// decoding the whole screen again.
final class PhotoThumbnailCache {
  nonisolated struct Key: Hashable, Sendable {
    var photo: PersistentIdentifier
    var edge: Int
  }

  static let shared = PhotoThumbnailCache()

  private final nonisolated class Box: NSObject {
    let key: Key
    init(_ key: Key) { self.key = key }
    override var hash: Int { key.hashValue }
    override func isEqual(_ object: Any?) -> Bool { (object as? Box)?.key == key }
  }

  /// `NSCache` holds objects, so each image sits in one.
  private final class Entry {
    let image: DecodedImage
    init(_ image: DecodedImage) { self.image = image }
  }

  private let images = NSCache<Box, Entry>()

  /// - Parameter byteLimit: About 300 thumbnails 200 px across.
  init(byteLimit: Int = 48 * 1024 * 1024) {
    images.totalCostLimit = byteLimit
  }

  subscript(key: Key) -> DecodedImage? {
    get { images.object(forKey: Box(key))?.image }
    set {
      if let newValue {
        images.setObject(Entry(newValue), forKey: Box(key), cost: newValue.byteCount)
      } else {
        images.removeObject(forKey: Box(key))
      }
    }
  }
}

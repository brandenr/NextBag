import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Shrinks a photo to a JPEG no larger than a given edge, on every platform,
/// so uploads to a recognizer stay small and stored photos don't fill iCloud.
enum ImageDownscaler {
  /// Large enough for part recognition, small enough to upload quickly.
  static let recognitionEdge = 1024
  /// Plenty for viewing a set photo full screen.
  static let storageEdge = 2048

  /// A JPEG of the image with its longest edge at most `maxEdge` pixels,
  /// upright, or nil if the data isn't an image.
  static func jpeg(from data: Data, maxEdge: Int, quality: Double = 0.8) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxEdge,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
  }
}

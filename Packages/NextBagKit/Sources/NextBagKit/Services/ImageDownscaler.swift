import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Shrinks a photo to a JPEG no larger than a given edge, on every platform,
/// so uploads to a recognizer stay small and stored photos don't fill iCloud.
public nonisolated enum ImageDownscaler {
  /// Large enough for part recognition, small enough to upload quickly.
  public static let recognitionEdge = 1024
  /// Plenty for viewing a set photo full screen.
  public static let storageEdge = 2048

  /// A JPEG of the image with its longest edge at most `maxEdge` pixels,
  /// upright, or nil if the data isn't an image.
  public static func jpeg(from data: Data, maxEdge: Int, quality: Double = 0.8) -> Data? {
    guard let image = Self.image(from: data, maxEdge: maxEdge) else { return nil }
    return encode(image, quality: quality)
  }

  /// A JPEG of an image already in memory, such as a camera frame, with its
  /// longest edge at most `maxEdge` pixels. Nil if it can't be drawn.
  public static func jpeg(from image: CGImage, maxEdge: Int, quality: Double = 0.8) -> Data? {
    guard let scaled = scaled(image, maxEdge: maxEdge) else { return nil }
    return encode(scaled, quality: quality)
  }

  /// The image itself when it already fits, else a copy drawn smaller.
  static func scaled(_ image: CGImage, maxEdge: Int) -> CGImage? {
    let longest = max(image.width, image.height)
    guard maxEdge > 0, longest > 0 else { return nil }
    guard longest > maxEdge else { return image }
    let scale = Double(maxEdge) / Double(longest)
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    guard let context = CGContext(
      data: nil,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }

  private static func encode(_ image: CGImage, quality: Double) -> Data? {
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
  }

  /// The image decoded upright with its longest edge at most `maxEdge`
  /// pixels, without decoding it at full size first. Nil if the data isn't
  /// an image.
  public static func image(from data: Data, maxEdge: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxEdge,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }
}

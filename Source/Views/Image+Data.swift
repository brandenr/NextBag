import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Image {
  /// Builds a SwiftUI image from stored photo bytes on iOS, iPadOS and macOS.
  init?(data: Data) {
    #if canImport(UIKit)
    guard let image = UIImage(data: data) else { return nil }
    self.init(uiImage: image)
    #elseif canImport(AppKit)
    guard let image = NSImage(data: data) else { return nil }
    self.init(nsImage: image)
    #endif
  }
}

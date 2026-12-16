import Foundation
import OSLog
import PhotosUI
import SwiftUI

extension PhotosPickerItem {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Photos")

  /// The picked photo's bytes, or nil when they couldn't be loaded. A
  /// failure is logged rather than dropped; a cancelled load isn't one.
  func loadImageData() async -> Data? {
    do {
      guard let data = try await loadTransferable(type: Data.self) else {
        Self.logger.error("A picked photo came back without data")
        return nil
      }
      return data
    } catch is CancellationError {
      return nil
    } catch {
      Self.logger.error("Loading a picked photo failed: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }
}

import Foundation
import NextBagKit
import OSLog
import SwiftData

/// Turns a set's SwiftData identifier into the text ID that Siri, Shortcuts
/// and Spotlight keep, and back. The text is the identifier's JSON (keys
/// sorted, so the same set always gets the same text) in base64url. It stays
/// the same across launches for one device's store.
public enum SetEntityID {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Intents")

  public static func string(for id: PersistentIdentifier) -> String? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    do {
      return try encoder.encode(id).base64EncodedString()
        .replacing("+", with: "-")
        .replacing("/", with: "_")
        .replacing("=", with: "")
    } catch {
      logger.error("A set's ID couldn't be encoded: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  /// Nil for text that isn't one of these IDs, such as one Shortcuts kept
  /// from an older install.
  public static func persistentID(from string: String) -> PersistentIdentifier? {
    var base64 = string.replacing("-", with: "+").replacing("_", with: "/")
    let remainder = base64.count % 4
    if remainder > 0 { base64 += String(repeating: "=", count: 4 - remainder) }
    guard let data = Data(base64Encoded: base64) else { return nil }
    do {
      return try JSONDecoder().decode(PersistentIdentifier.self, from: data)
    } catch {
      logger.notice("Text isn't a set ID: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }
}

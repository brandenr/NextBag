import Foundation

/// A set as a catalog (Rebrickable, Brickset) describes it.
struct CatalogSet: Hashable, Sendable {
  var setNumber: String
  var name: String
  var theme: String
  var year: Int?
  var pieceCount: Int?
  var imageURL: URL?
}

/// One line of a set's parts list. Stickers and printed pieces are parts too.
struct CatalogPart: Hashable, Sendable {
  enum Kind: String, Hashable, Sendable {
    case brick, sticker, printed, minifigure, other
  }

  var partNumber: String
  var name: String
  var color: String?
  var quantity: Int
  var kind: Kind
  var imageURL: URL?
  /// The color as hex, like "C91A09", where the catalog gives it.
  var colorHex: String? = nil
  var isTransparent = false
}

/// A building instructions booklet for a set.
struct InstructionBooklet: Hashable, Sendable {
  var title: String
  var pdfURL: URL
}

extension InstructionBooklet {
  /// One booklet a line as "title<TAB>link", for storing with a set.
  static func encodeList(_ booklets: [InstructionBooklet]) -> String {
    booklets.map { booklet in
      let title = booklet.title.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
      return "\(title)\t\(booklet.pdfURL.absoluteString)"
    }
    .joined(separator: "\n")
  }

  /// Reads `encodeList`'s text back, skipping lines without an https link.
  static func decodeList(_ text: String) -> [InstructionBooklet] {
    text.split(separator: "\n").compactMap { line in
      let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2, let url = URL(string: String(parts[1])), url.scheme?.lowercased() == "https" else { return nil }
      return InstructionBooklet(title: String(parts[0]), pdfURL: url)
    }
  }
}

/// Something a photo might show (a part, a whole set or a minifigure), with
/// how sure the recognizer is (0...1). IDs are the recognizer's own, which
/// for Brickognize are BrickLink numbers.
struct RecognizedItem: Hashable, Sendable, Identifiable {
  enum Kind: String, Hashable, Sendable {
    case part, set, minifigure, other
  }

  var kind: Kind
  var itemID: String
  var name: String
  var imageURL: URL?
  var confidence: Double

  var id: String { "\(kind.rawValue)|\(itemID)" }
}

enum ServiceError: Error, Equatable, Sendable {
  /// The feature has no backing service yet, or it isn't set up on this device.
  case notConfigured(feature: String)
  case notFound
  case badResponse(statusCode: Int)
  /// The service answered with something the app couldn't read.
  case unreadableResponse
}

extension ServiceError {
  var isNotConfigured: Bool {
    if case .notConfigured = self { return true }
    return false
  }
}

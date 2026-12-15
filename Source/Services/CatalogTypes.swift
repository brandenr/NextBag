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
}

/// A building instructions booklet for a set.
struct InstructionBooklet: Hashable, Sendable {
  var title: String
  var pdfURL: URL
}

/// A part a photo might show, with how sure the recognizer is (0...1).
struct PartMatch: Hashable, Sendable {
  var part: CatalogPart
  var confidence: Double
}

enum ServiceError: Error, Equatable, Sendable {
  /// The feature has no backing service yet, or it isn't set up on this device.
  case notConfigured(feature: String)
  case notFound
  case badResponse(statusCode: Int)
}

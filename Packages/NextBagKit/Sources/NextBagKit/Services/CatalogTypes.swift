import Foundation

/// A set as a catalog (Rebrickable, Brickset) describes it.
public nonisolated struct CatalogSet: Hashable, Sendable {
  public var setNumber: String
  public var name: String
  public var theme: String
  public var year: Int?
  public var pieceCount: Int?
  public var imageURL: URL?
}

/// One line of a set's parts list. Stickers and printed pieces are parts too.
public nonisolated struct CatalogPart: Hashable, Sendable {
  public nonisolated enum Kind: String, Hashable, Sendable {
    case brick, sticker, printed, minifigure, other
  }

  public var partNumber: String
  public var name: String
  public var color: String?
  public var quantity: Int
  public var kind: Kind
  public var imageURL: URL?
  /// The color as hex, like "C91A09", where the catalog gives it.
  public var colorHex: String? = nil
  public var isTransparent = false
}

/// A building instructions booklet for a set.
public nonisolated struct InstructionBooklet: Hashable, Sendable, Identifiable {
  public var title: String
  public var pdfURL: URL

  public init(title: String, pdfURL: URL) {
    self.title = title
    self.pdfURL = pdfURL
  }

  public var id: URL { pdfURL }
}

public nonisolated extension InstructionBooklet {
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
public nonisolated struct RecognizedItem: Hashable, Sendable, Identifiable {
  public nonisolated enum Kind: String, Hashable, Sendable {
    case part, set, minifigure, other
  }

  public var kind: Kind
  public var itemID: String
  public var name: String
  public var imageURL: URL?
  public var confidence: Double

  public var id: String { "\(kind.rawValue)|\(itemID)" }
}

public nonisolated enum ServiceError: Error, Equatable, Sendable {
  /// The feature has no backing service yet, or it isn't set up on this device.
  case notConfigured(feature: String)
  /// The service has no such item (HTTP 404, or its own "not found").
  case notFound
  /// The service refused the request's key (HTTP 401 or 403). Services that
  /// need a key turn this into `notConfigured`, naming their key.
  case unauthorized
  /// Too many requests (HTTP 429), or a daily limit used up.
  case rateLimited
  /// Any other status outside 2xx; -1 when the response wasn't HTTP.
  case badResponse(statusCode: Int)
  /// The service answered with something the app couldn't read.
  case unreadableResponse
}

public nonisolated extension ServiceError {
  var isNotConfigured: Bool {
    if case .notConfigured = self { return true }
    return false
  }

  /// The error an HTTP status means, or nil for a 2xx success. Every
  /// `HTTPClient` maps statuses here, so callers match named cases rather
  /// than status numbers.
  init?(httpStatus status: Int) {
    switch status {
    case 200..<300: return nil
    case 401, 403: self = .unauthorized
    case 404: self = .notFound
    case 429: self = .rateLimited
    default: self = .badResponse(statusCode: status)
    }
  }
}

/// What a failed service call means for the user, worked out once so each
/// feature only picks its own words for it.
public nonisolated enum ServiceFailure: Equatable, Sendable {
  /// The task or its request was cancelled.
  case cancelled
  /// No connection: offline, the connection dropped or the host wasn't found.
  case offline
  /// Another network failure, such as a timeout.
  case unreachable
  /// There's no key, or the service refused it.
  case needsKey
  /// Too many requests, or a daily limit is used up.
  case busy
  /// The service has no such item.
  case notFound
  /// Anything else, such as a response the app couldn't read.
  case other

  public init(_ error: any Error) {
    if error is CancellationError {
      self = .cancelled
    } else if let urlError = error as? URLError {
      switch urlError.code {
      case .cancelled: self = .cancelled
      case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost:
        self = .offline
      default: self = .unreachable
      }
    } else {
      switch error as? ServiceError {
      case .notConfigured: self = .needsKey
      case .rateLimited: self = .busy
      case .notFound: self = .notFound
      // A keyed service turns `.unauthorized` into `.notConfigured` with its
      // key's name; one still here came from a service that takes no key.
      case .unauthorized, .badResponse, .unreadableResponse, nil: self = .other
      }
    }
  }

  /// A failure that would fail every remaining set of a batch (such as a
  /// catalog fill) the same way, so the batch should stop rather than go on.
  public var stopsEverySet: Bool {
    switch self {
    case .cancelled, .offline, .needsKey, .busy: true
    case .unreachable, .notFound, .other: false
    }
  }

  /// The service couldn't be reached at all.
  public var isConnectionProblem: Bool { self == .offline || self == .unreachable }
}

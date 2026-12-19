import Foundation

/// A set as a catalog (Rebrickable, Brickset) describes it.
public nonisolated struct CatalogSet: Hashable, Sendable, Codable {
  public var setNumber: String
  public var name: String
  public var theme: String
  public var year: Int?
  public var pieceCount: Int?
  public var imageURL: URL?

  public init(setNumber: String, name: String, theme: String, year: Int? = nil, pieceCount: Int? = nil, imageURL: URL? = nil) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.year = year
    self.pieceCount = pieceCount
    self.imageURL = imageURL
  }

  /// "#75192 · Star Wars · 2017", or whichever of these the set has.
  public var detailLine: String {
    var parts = ["#\(SetDetailsDraft.cleanedSetNumber(setNumber))"]
    let theme = theme.trimmingCharacters(in: .whitespacesAndNewlines)
    if !theme.isEmpty { parts.append(theme) }
    if let year { parts.append(String(year)) }
    return parts.joined(separator: " · ")
  }
}

/// A top-level catalog theme, such as "Star Wars", for narrowing a search.
public nonisolated struct CatalogTheme: Hashable, Sendable, Identifiable {
  /// The catalog's own ID for the theme.
  public var id: Int
  public var name: String

  public init(id: Int, name: String) {
    self.id = id
    self.name = name
  }
}

/// What to look for in the whole catalog: words or a set number, a theme,
/// or both. Pages count from 1.
public nonisolated struct CatalogQuery: Hashable, Sendable {
  public var text: String
  public var theme: CatalogTheme?
  public var page: Int

  public init(text: String = "", theme: CatalogTheme? = nil, page: Int = 1) {
    self.text = text
    self.theme = theme
    self.page = page
  }

  /// The words searched for, without surrounding spaces.
  public var searchText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Whether there's anything to search for: some words, or a theme to browse.
  public var isEmpty: Bool { searchText.isEmpty && theme == nil }
}

/// One page of catalog search results.
public nonisolated struct CatalogPage: Hashable, Sendable {
  public var sets: [CatalogSet]
  /// How many sets match in all, across every page.
  public var totalCount: Int
  /// Whether a later page has more.
  public var hasMore: Bool

  public init(sets: [CatalogSet], totalCount: Int, hasMore: Bool) {
    self.sets = sets
    self.totalCount = totalCount
    self.hasMore = hasMore
  }
}

/// One line of a set's parts list. Stickers and printed pieces are parts too.
public nonisolated struct CatalogPart: Hashable, Sendable, Codable {
  public nonisolated enum Kind: String, Hashable, Sendable, Codable {
    case brick, sticker, printed, minifigure, other
  }

  public var partNumber: String
  public var name: String
  public var color: String?
  public var quantity: Int
  public var kind: Kind
  public var imageURL: URL?
  /// The color as hex, like "C91A09", where the catalog gives it.
  public var colorHex: String?
  public var isTransparent: Bool

  public init(
    partNumber: String, name: String, color: String?, quantity: Int, kind: Kind, imageURL: URL? = nil,
    colorHex: String? = nil, isTransparent: Bool = false
  ) {
    self.partNumber = partNumber
    self.name = name
    self.color = color
    self.quantity = quantity
    self.kind = kind
    self.imageURL = imageURL
    self.colorHex = colorHex
    self.isTransparent = isTransparent
  }
}

/// A minifigure that comes with a set, as the catalog lists it.
public nonisolated struct CatalogMinifigure: Hashable, Sendable, Identifiable {
  /// The catalog's number for the figure, such as "fig-000123".
  public var figureNumber: String
  public var name: String
  /// How many of the figure come with the set.
  public var quantity: Int
  public var imageURL: URL?

  public init(figureNumber: String, name: String, quantity: Int, imageURL: URL? = nil) {
    self.figureNumber = figureNumber
    self.name = name
    self.quantity = quantity
    self.imageURL = imageURL
  }

  public var id: String { figureNumber }
}

/// A building instructions booklet for a set. Stored with sets since schema
/// version 5 (`LegoSet.instructionBooklets`): add only optional properties,
/// or builds without them can't read what newer ones saved.
public nonisolated struct InstructionBooklet: Hashable, Sendable, Identifiable, Codable {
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

  public init(kind: Kind, itemID: String, name: String, imageURL: URL? = nil, confidence: Double) {
    self.kind = kind
    self.itemID = itemID
    self.name = name
    self.imageURL = imageURL
    self.confidence = confidence
  }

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
}

import Foundation

// Each outside data source sits behind one of these protocols, so a feature
// can swap a source (Rebrickable today, another catalog later) or use a fake
// in tests and previews without touching its views.

/// Set details, parts lists and themes (planned source: Rebrickable).
public nonisolated protocol SetCatalog: Sendable {
  func set(number: String) async throws -> CatalogSet
  func parts(inSet setNumber: String) async throws -> [CatalogPart]
  /// The minifigures that come with a set. Throws `ServiceError.notFound`
  /// when the catalog doesn't know the set.
  func minifigures(inSet setNumber: String) async throws -> [CatalogMinifigure]
  /// Sets that contain a part, ranked for suggestions: a catalog may look
  /// through only a part's commonest colors, so this isn't a full list.
  func sets(containingPart partNumber: String) async throws -> [CatalogSet]
  /// The catalog's own number for a part, which can differ from the number
  /// a recognizer or a person gives (Brickognize uses BrickLink's numbers).
  /// Throws `ServiceError.notFound` for a part the catalog doesn't know.
  func catalogPartNumber(for partNumber: String) async throws -> String
  /// One page of every set in the catalog that matches, owned or not.
  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage
  /// The top-level themes, by name, for narrowing a search.
  func themes() async throws -> [CatalogTheme]
}

public nonisolated extension SetCatalog {
  /// A catalog that numbers parts the way they're given needs no lookup.
  func catalogPartNumber(for partNumber: String) async throws -> String {
    partNumber.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// Instruction booklets (planned source: Brickset).
public nonisolated protocol InstructionsProvider: Sendable {
  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet]
}

/// Identifies what a photo shows: single parts, a whole set or a minifigure
/// (source: Brickognize). Results come most likely first.
public nonisolated protocol PartRecognizer: Sendable {
  func recognize(imageData: Data) async throws -> [RecognizedItem]
}

/// A set's retail price and availability at LEGO.com (source: Brickset).
public nonisolated protocol PriceProvider: Sendable {
  /// The set's LEGO.com details in a region. Throws `ServiceError.notFound`
  /// when the source doesn't know the set; a set it knows without a price
  /// there comes back with a nil `price`.
  func retailInfo(forSet setNumber: String, region: RetailRegion) async throws -> RetailInfo
}

/// Links that open a set at stores, for checking prices on each store's own
/// site. Built from the set alone: no network, no key.
public nonisolated protocol StoreLinkProvider: Sendable {
  /// The links for a set, in the order they show. A set with no number is
  /// searched for by name where a store can do that.
  func links(forSetNumber setNumber: String, name: String) -> [StoreLink]
}

/// The network seam every web-backed service uses, so tests never go online.
public nonisolated protocol HTTPClient: Sendable {
  /// Sends the request and returns the body of a 2xx response. Any other
  /// status throws the `ServiceError` that `ServiceError(httpStatus:)` names.
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

nonisolated extension URLSession: HTTPClient {
  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await data(for: request)
    guard let httpResponse = response as? HTTPURLResponse else {
      throw ServiceError.badResponse(statusCode: -1)
    }
    if let error = ServiceError(httpStatus: httpResponse.statusCode) { throw error }
    return (data, httpResponse)
  }
}

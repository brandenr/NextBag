import Foundation

// Each outside data source sits behind one of these protocols, so a feature
// can swap a source (Rebrickable today, another catalog later) or use a fake
// in tests and previews without touching its views.

/// Set details, parts lists and themes (planned source: Rebrickable).
public nonisolated protocol SetCatalog: Sendable {
  func set(number: String) async throws -> CatalogSet
  func parts(inSet setNumber: String) async throws -> [CatalogPart]
  /// Sets that contain a part, for "which of my sets is this piece from?".
  func sets(containingPart partNumber: String) async throws -> [CatalogSet]
  /// One page of every set in the catalog that matches, owned or not.
  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage
  /// The top-level themes, by name, for narrowing a search.
  func themes() async throws -> [CatalogTheme]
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

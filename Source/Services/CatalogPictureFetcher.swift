import Foundation

/// Where a set's picture comes from, so the backfill can use another source
/// (or a fake in tests) without changing.
protocol SetPictureSource: Sendable {
  /// A JPEG of the set, ready to store. Throws `ServiceError.notFound` when
  /// the source has no such set or no picture of it.
  func picture(forSetNumber setNumber: String) async throws -> Data
}

/// Gets a set's picture from the catalog: looks the set up, downloads its
/// image and shrinks it to a JPEG small enough to sync through iCloud.
struct CatalogPictureFetcher: SetPictureSource {
  /// Sharp on a wide card or the set's page, and roughly 100 KB as a JPEG.
  static let pictureEdge = 1024

  var catalog: any SetCatalog
  var http: any HTTPClient = URLSession.shared
  var maxEdge = CatalogPictureFetcher.pictureEdge

  func picture(forSetNumber setNumber: String) async throws -> Data {
    let set = try await catalog.set(number: setNumber)
    // Only the catalog's own https address; the download carries no key.
    guard let url = set.imageURL, url.scheme?.lowercased() == "https" else { throw ServiceError.notFound }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    let data: Data
    do {
      data = try await http.send(request).0
    } catch ServiceError.badResponse(statusCode: 404) {
      throw ServiceError.notFound
    }
    guard let jpeg = await Self.shrink(data, maxEdge: maxEdge) else { throw ServiceError.unreadableResponse }
    return jpeg
  }

  /// Decodes and re-encodes off the main actor.
  @concurrent
  private static func shrink(_ data: Data, maxEdge: Int) async -> Data? {
    ImageDownscaler.jpeg(from: data, maxEdge: maxEdge)
  }
}

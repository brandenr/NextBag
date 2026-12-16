import Foundation

/// What a set can still get from the catalogs.
struct CatalogNeeds: OptionSet, Hashable, Sendable {
  let rawValue: Int
  /// A picture of the set.
  static let picture = CatalogNeeds(rawValue: 1 << 0)
  /// Empty details such as the piece count, name or theme.
  static let details = CatalogNeeds(rawValue: 1 << 1)
  /// Links to the instruction booklets (needs a Brickset key).
  static let instructions = CatalogNeeds(rawValue: 1 << 2)

  static let all: CatalogNeeds = [.picture, .details, .instructions]
}

/// What one lookup found for a set. Each part is nil when it wasn't asked
/// for or the source had nothing for it.
struct CatalogFill: Sendable {
  var details: CatalogSet?
  var picture: Data?
  var booklets: [InstructionBooklet]?

  var isEmpty: Bool { details == nil && picture == nil && booklets == nil }
}

/// Where a set's picture, details and instructions come from, so the
/// backfill can use another source (or a fake in tests) without changing.
protocol SetPictureSource: Sendable {
  /// A JPEG of the set, ready to store. Throws `ServiceError.notFound` when
  /// the source has no such set or no picture of it.
  func picture(forSetNumber setNumber: String) async throws -> Data
  /// Everything in `needs` the source can find. Throws `ServiceError.notFound`
  /// when it found nothing at all.
  func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill
}

extension SetPictureSource {
  /// A picture-only source fills only pictures.
  func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill {
    guard needs.contains(.picture) else { throw ServiceError.notFound }
    return CatalogFill(picture: try await picture(forSetNumber: setNumber))
  }
}

/// Gets a set's picture and details from the catalog (looks the set up,
/// downloads its image and shrinks it to a JPEG small enough to sync through
/// iCloud), and its instruction links when an instructions source is set.
struct CatalogPictureFetcher: SetPictureSource {
  /// Sharp on a wide card or the set's page, and roughly 100 KB as a JPEG.
  static let pictureEdge = 1024

  var catalog: any SetCatalog
  /// Nil skips instructions.
  var instructions: (any InstructionsProvider)? = nil
  var http: any HTTPClient = URLSession.shared
  var maxEdge = CatalogPictureFetcher.pictureEdge

  /// Brickset's error, marked so a stopped fill can say which service stopped it.
  struct InstructionsServiceError: Error {
    let underlying: any Error
  }

  func picture(forSetNumber setNumber: String) async throws -> Data {
    try await download(try await catalog.set(number: setNumber))
  }

  func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill {
    var fill = CatalogFill()
    if !needs.isDisjoint(with: [.picture, .details]) {
      do {
        let set = try await catalog.set(number: setNumber)
        if needs.contains(.details) { fill.details = set }
        if needs.contains(.picture) {
          do {
            fill.picture = try await download(set)
          } catch {
            // Without details to keep, a missing picture is the set's result.
            if !needs.contains(.details) || CatalogPictureBackfill.stopReason(for: error) != nil { throw error }
          }
        }
      } catch ServiceError.notFound where needs.contains(.instructions) && instructions != nil {
        // Rebrickable has nothing for it, but Brickset may still have its
        // instructions.
      }
    }
    var instructionsError: (any Error)?
    if needs.contains(.instructions), let instructions {
      do {
        fill.booklets = try await instructions.booklets(forSet: setNumber)
      } catch {
        if error is CancellationError { throw error }
        // Instructions are extra: no key, a refused key or a busy Brickset
        // leaves them for a later fill without failing the set.
        instructionsError = error
      }
    }
    guard !fill.isEmpty else {
      // Nothing else came back, so a Brickset problem that would fail every
      // set (a refused key, offline, too many requests) ends the run, named
      // as Brickset's, instead of reading as a set the catalog doesn't have.
      if let instructionsError, CatalogPictureBackfill.stopReason(for: instructionsError) != nil {
        throw InstructionsServiceError(underlying: instructionsError)
      }
      throw ServiceError.notFound
    }
    return fill
  }

  private func download(_ set: CatalogSet) async throws -> Data {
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

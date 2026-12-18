import Foundation
import SwiftData

/// A set the catalog fill can complete: `LegoSet` in the app, a plain
/// class in tests.
public protocol CatalogPictureTarget: AnyObject {
  /// Deleted, here or on another device. Checked before reading anything
  /// else, since reading a deleted, saved model's properties can crash.
  var isGone: Bool { get }
  var setNumber: String { get }
  /// Read again just before each lookup, since sync or the user may have
  /// added a photo while a fill ran.
  var needsCatalogPicture: Bool { get }
  /// Saves the picture with the set. False when the set is gone; throws
  /// when the save fails, so a run counts only pictures that were kept.
  func attachCatalogPicture(_ jpeg: Data) throws -> Bool
  /// Everything the set could still get. Read again before each lookup.
  var catalogNeeds: CatalogNeeds { get }
  /// Saves what a lookup found, filling only what's still empty. False when
  /// the set is gone or nothing was new; throws when the save fails.
  func applyCatalogFill(_ fill: CatalogFill) throws -> Bool
}

public extension CatalogPictureTarget where Self: PersistentModel {
  var isGone: Bool { isDeleted || modelContext == nil }
}

public extension CatalogPictureTarget {
  /// A plain object is never deleted from a store.
  var isGone: Bool { false }

  /// A target that only takes pictures.
  var catalogNeeds: CatalogNeeds { needsCatalogPicture ? .picture : [] }

  func applyCatalogFill(_ fill: CatalogFill) throws -> Bool {
    guard let picture = fill.picture, needsCatalogPicture else { return false }
    return try attachCatalogPicture(picture)
  }
}

/// What a set can still get from the catalogs.
public nonisolated struct CatalogNeeds: OptionSet, Hashable, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  /// A picture of the set.
  public static let picture = CatalogNeeds(rawValue: 1 << 0)
  /// Empty details such as the piece count, name or theme.
  public static let details = CatalogNeeds(rawValue: 1 << 1)
  /// Links to the instruction booklets (needs a Brickset key).
  public static let instructions = CatalogNeeds(rawValue: 1 << 2)

  public static let all: CatalogNeeds = [.picture, .details, .instructions]
}

/// What one lookup found for a set. Each part is nil when it wasn't asked
/// for or the source had nothing for it.
public nonisolated struct CatalogFill: Sendable {
  public var details: CatalogSet?
  public var picture: Data?
  public var booklets: [InstructionBooklet]?
  /// The catalog has a picture, but downloading it failed in a way a later
  /// try may not (a timeout, a server error). Such a set isn't left to rest.
  public var pictureDownloadFailed = false

  public init(details: CatalogSet? = nil, picture: Data? = nil, booklets: [InstructionBooklet]? = nil) {
    self.details = details
    self.picture = picture
    self.booklets = booklets
  }

  public var isEmpty: Bool { details == nil && picture == nil && booklets == nil }
}

/// Where a set's picture, details and instructions come from, so the
/// backfill can use another source (or a fake in tests) without changing.
public nonisolated protocol SetPictureSource: Sendable {
  /// A JPEG of the set, ready to store. Throws `ServiceError.notFound` when
  /// the source has no such set or no picture of it.
  func picture(forSetNumber setNumber: String) async throws -> Data
  /// Everything in `needs` the source can find. Throws `ServiceError.notFound`
  /// when it found nothing at all.
  func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill
}

public nonisolated extension SetPictureSource {
  /// A picture-only source fills only pictures.
  func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill {
    guard needs.contains(.picture) else { throw ServiceError.notFound }
    return CatalogFill(picture: try await picture(forSetNumber: setNumber))
  }
}

/// Gets a set's picture and details from the catalog (looks the set up,
/// downloads its image and shrinks it to a JPEG small enough to sync through
/// iCloud), and its instruction links when an instructions source is set.
public nonisolated struct CatalogPictureFetcher: SetPictureSource {
  /// Sharp on a wide card or the set's page, and roughly 100 KB as a JPEG.
  public static let pictureEdge = 1024

  public var catalog: any SetCatalog
  /// Nil skips instructions.
  public var instructions: (any InstructionsProvider)? = nil
  /// Downloads the picture; the app passes `AppServices.http`.
  public var http: any HTTPClient
  public var maxEdge = CatalogPictureFetcher.pictureEdge

  public init(
    catalog: any SetCatalog,
    instructions: (any InstructionsProvider)? = nil,
    http: any HTTPClient,
    maxEdge: Int = CatalogPictureFetcher.pictureEdge
  ) {
    self.catalog = catalog
    self.instructions = instructions
    self.http = http
    self.maxEdge = maxEdge
  }

  /// Brickset's error, marked so a stopped fill can say which service stopped it.
  public nonisolated struct InstructionsServiceError: Error {
    public let underlying: any Error

    public init(underlying: any Error) {
      self.underlying = underlying
    }
  }

  public func picture(forSetNumber setNumber: String) async throws -> Data {
    try await picture(for: try await catalog.set(number: setNumber))
  }

  /// The picture of a set the catalog already sent, such as a search
  /// result, without looking the set up again.
  public func picture(for set: CatalogSet) async throws -> Data {
    try await download(set)
  }

  /// A catalog picture from its web address, such as a recognized part's,
  /// shrunk to `maxEdge`.
  public func picture(at url: URL) async throws -> Data {
    try await download(url)
  }

  public func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill {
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
            if !needs.contains(.details) || ServiceFailure(error).stopsEverySet { throw error }
            fill.pictureDownloadFailed = error as? ServiceError != .notFound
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
      if let instructionsError, ServiceFailure(instructionsError).stopsEverySet {
        throw InstructionsServiceError(underlying: instructionsError)
      }
      throw ServiceError.notFound
    }
    return fill
  }

  private func download(_ set: CatalogSet) async throws -> Data {
    guard let url = set.imageURL else { throw ServiceError.notFound }
    return try await download(url)
  }

  private func download(_ url: URL) async throws -> Data {
    // Only the catalog's own https address; the download carries no key.
    guard url.scheme?.lowercased() == "https" else { throw ServiceError.notFound }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    let data = try await http.send(request).0
    guard let jpeg = await Self.shrink(data, maxEdge: maxEdge) else { throw ServiceError.unreadableResponse }
    return jpeg
  }

  /// Decodes and re-encodes off the main actor.
  @concurrent
  private static func shrink(_ data: Data, maxEdge: Int) async -> Data? {
    ImageDownscaler.jpeg(from: data, maxEdge: maxEdge)
  }
}

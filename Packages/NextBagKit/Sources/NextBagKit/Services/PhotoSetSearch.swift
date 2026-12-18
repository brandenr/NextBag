import Foundation

/// Recognize what a photo shows, then find the sets it could be from. The
/// one copy of that flow, shared by Photo Lookup in the add sheet, the photo
/// matches page and Visual Intelligence. Works over the service protocols,
/// so it is tested with fakes.
public nonisolated struct PhotoSetSearch: Sendable {
  public var recognizer: any PartRecognizer
  public var finder: SetFinder

  public init(recognizer: any PartRecognizer, finder: SetFinder) {
    self.recognizer = recognizer
    self.finder = finder
  }

  public init(services: AppServices) {
    self.init(recognizer: services.partRecognizer, finder: SetFinder(catalog: services.catalog))
  }

  /// This search with the finder's cut lifted, for callers that put owned
  /// sets first and cut afterwards (`ownedFirst(limit:)`).
  public func rankingEveryMatch() -> PhotoSetSearch {
    var search = self
    search.finder.maximumCandidates = .max
    return search
  }

  /// What the photo showed and the sets it could be from.
  public nonisolated struct Result: Sendable {
    public var recognized: [RecognizedItem]
    public var candidates: [SetCandidate]
    /// The catalog isn't set up (no key), so pieces couldn't be looked up.
    public var needsCatalog: Bool
    /// Finding the sets failed after the photo was recognized. What was
    /// recognized is still worth showing.
    public var findFailure: (any Error)?

    public init(recognized: [RecognizedItem], candidates: [SetCandidate] = [], needsCatalog: Bool = false, findFailure: (any Error)? = nil) {
      self.recognized = recognized
      self.candidates = candidates
      self.needsCatalog = needsCatalog
      self.findFailure = findFailure
    }
  }

  /// Shrinks a photo to the size the recognizer takes, or nil if the data
  /// isn't an image. Off the caller's actor.
  @concurrent
  public static func upload(from imageData: Data) async -> Data? {
    ImageDownscaler.jpeg(from: imageData, maxEdge: ImageDownscaler.recognitionEdge)
  }

  /// Recognizes the photo (already shrunk with `upload(from:)`), then finds
  /// its sets. Throws only when recognizing fails.
  public func run(upload: Data, ownedSetNumbers: Set<String>) async throws -> Result {
    let recognized = try await recognize(upload: upload)
    return await findSets(for: recognized, ownedSetNumbers: ownedSetNumbers)
  }

  public func recognize(upload: Data) async throws -> [RecognizedItem] {
    try await recognizer.recognize(imageData: upload)
  }

  /// The sets for what was recognized. Nothing recognized finds nothing,
  /// without asking the catalog.
  public func findSets(for recognized: [RecognizedItem], ownedSetNumbers: Set<String>) async -> Result {
    guard !recognized.isEmpty else { return Result(recognized: recognized) }
    do {
      let found = try await finder.candidates(for: recognized, ownedSetNumbers: ownedSetNumbers)
      return Result(recognized: recognized, candidates: found.candidates, needsCatalog: found.needsCatalog)
    } catch {
      return Result(recognized: recognized, findFailure: error)
    }
  }
}

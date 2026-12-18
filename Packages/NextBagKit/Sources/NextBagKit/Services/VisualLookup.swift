import Foundation

/// One result for a camera or screenshot lookup (Visual Intelligence), in
/// the order to show them.
public nonisolated enum VisualMatch: Hashable, Sendable {
  /// A set the collection has; open the collection's copy.
  case ownedSet(CatalogSet)
  /// A set from the catalog that the collection doesn't have.
  case catalogSet(CatalogSet)
  /// A piece the recognizer saw, for finding which sets have it.
  case piece(RecognizedItem)
}

/// Answers a Visual Intelligence lookup: recognizes the captured image and
/// finds its sets with `PhotoSetSearch`, within time limits, since the
/// system waits on the answer. Owned sets come first, then catalog sets,
/// then the pieces seen. Slow or failed lookups give fewer results, never
/// an error.
public nonisolated struct VisualLookup: Sendable {
  public var search: PhotoSetSearch
  /// How long recognizing the image may take. Past it there's nothing to show.
  public var recognitionLimit: Duration
  /// How long finding the sets may take. Past it only sets the recognizer
  /// named itself are shown.
  public var findingLimit: Duration
  /// A short list: the page shows everything (More Results).
  public var maximumSets: Int
  public var maximumPieces: Int

  public init(
    search: PhotoSetSearch,
    recognitionLimit: Duration = .seconds(6),
    findingLimit: Duration = .seconds(5),
    maximumSets: Int = 12,
    maximumPieces: Int = 3
  ) {
    self.search = search
    self.recognitionLimit = recognitionLimit
    self.findingLimit = findingLimit
    self.maximumSets = maximumSets
    self.maximumPieces = maximumPieces
  }

  /// The results for an image already shrunk for upload
  /// (`PhotoSetSearch.upload(from:)`).
  public func matches(upload: Data, ownedSetNumbers: Set<String>) async -> [VisualMatch] {
    // Owned sets are put first below, so the finder mustn't cut the list
    // by score before that; `maximumSets` caps it afterwards.
    let search = {
      var search = self.search
      search.finder.maximumCandidates = .max
      return search
    }()
    let recognized: [RecognizedItem]
    do {
      recognized = try await TimeLimit.run(recognitionLimit) { try await search.recognize(upload: upload) } ?? []
    } catch {
      return []
    }
    guard !recognized.isEmpty else { return [] }

    let found = await TimeLimit.runOrNil(findingLimit) {
      await search.findSets(for: recognized, ownedSetNumbers: ownedSetNumbers)
    }
    let candidates = found?.candidates
      ?? search.finder.recognizedSetsOnly(recognized, ownedSetNumbers: ownedSetNumbers)
    return arrange(candidates: candidates, recognized: recognized)
  }

  /// Owned sets first, then catalog sets (each in ranked order, capped
  /// together), then the likeliest pieces.
  public func arrange(candidates: [SetCandidate], recognized: [RecognizedItem]) -> [VisualMatch] {
    let sets = candidates.filter(\.isOwned) + candidates.filter { !$0.isOwned }
    let setMatches = sets.prefix(maximumSets).map { candidate in
      candidate.isOwned ? VisualMatch.ownedSet(candidate.set) : .catalogSet(candidate.set)
    }
    let pieces = recognized
      .filter { $0.kind == .part && $0.confidence >= search.finder.minimumConfidence }
      .prefix(maximumPieces)
      .map(VisualMatch.piece)
    return setMatches + pieces
  }
}

import Foundation

/// A set a photo may have come from, with why it was picked.
public nonisolated struct SetCandidate: Identifiable, Hashable, Sendable {
  public var set: CatalogSet
  /// The recognizer's guesses for the piece that this set contains, best first.
  public var matchedPieces: [String]
  /// The recognizer named this set itself, as for a photo of a whole build.
  public var matchedWholeSet: Bool
  /// Already in the collection.
  public var isOwned: Bool
  public var score: Double

  public var id: String { self.set.setNumber }
}

/// Turns what a photo shows into a ranked list of sets it could be from:
/// sets the recognizer names directly come first, then sets that contain its
/// likeliest guesses for the piece, with sets already in the collection
/// ahead of others that match about as well. The recognizer's results are alternative
/// guesses for one piece, not separate pieces, so a set is scored by its best
/// matching guess and guesses never add up. Rare pieces count for more than
/// common ones, since a printed tile narrows things down far more than a 2x4
/// brick.
/// Works over the service protocols, so it is tested with fakes.
public nonisolated struct SetFinder: Sendable {
  public var catalog: any SetCatalog
  /// How many guesses for the piece to look up. Each costs catalog requests.
  public var maximumPieces = 3
  /// Pieces the recognizer is less sure of than this are skipped.
  public var minimumConfidence = 0.25
  public var maximumCandidates = SetFinder.defaultMaximumCandidates
  /// How many sets a lookup shows unless told otherwise.
  public static let defaultMaximumCandidates = 30

  public init(catalog: any SetCatalog, maximumPieces: Int = 3, minimumConfidence: Double = 0.25, maximumCandidates: Int = SetFinder.defaultMaximumCandidates) {
    self.catalog = catalog
    self.maximumPieces = maximumPieces
    self.minimumConfidence = minimumConfidence
    self.maximumCandidates = maximumCandidates
  }

  /// What the photo was found to show, and the sets it could be from.
  public nonisolated struct Result: Sendable {
    public var recognized: [RecognizedItem]
    public var candidates: [SetCandidate]
    /// The catalog isn't set up (no key), so pieces couldn't be looked up.
    public var needsCatalog = false
  }

  public func candidates(for recognized: [RecognizedItem], ownedSetNumbers: Set<String>) async throws -> Result {
    let wholeSets = recognized.filter { $0.kind == .set && $0.confidence >= minimumConfidence }
    let pieces = Array(recognized.filter { $0.kind == .part && $0.confidence >= minimumConfidence }.prefix(maximumPieces))

    var needsCatalog = false
    // One failed request (rate limit, bad response) shouldn't throw away what
    // the others found; it's thrown only when nothing turned up at all.
    var firstFailure: (any Error)?
    var namedSets: [(item: RecognizedItem, set: CatalogSet)] = []
    for item in wholeSets.prefix(3) {
      do {
        namedSets.append((item, try await catalog.set(number: item.itemID)))
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        // The catalog doesn't know it, isn't set up or didn't answer; still
        // offer what the recognizer said.
        if let error = error as? ServiceError, error.isNotConfigured {
          needsCatalog = true
        } else if (error as? ServiceError) != ServiceError.notFound {
          firstFailure = firstFailure ?? error
        }
        namedSets.append((item, Self.placeholder(for: item)))
      }
    }

    var setsByPiece: [(item: RecognizedItem, sets: [CatalogSet])] = []
    for piece in pieces where !needsCatalog {
      do {
        setsByPiece.append((piece, try await catalog.sets(containingPart: piece.itemID)))
      } catch ServiceError.notFound {
        continue
      } catch let error as ServiceError where error.isNotConfigured {
        needsCatalog = true
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        firstFailure = firstFailure ?? error
      }
    }
    if let firstFailure, namedSets.isEmpty, setsByPiece.isEmpty {
      throw firstFailure
    }

    let candidates = Self.rank(
      namedSets: namedSets,
      setsByPiece: setsByPiece,
      ownedSetNumbers: ownedSetNumbers,
      limit: maximumCandidates
    )
    return Result(recognized: recognized, candidates: candidates, needsCatalog: needsCatalog)
  }

  /// The sets the recognizer named outright, as the recognizer described
  /// them, without asking the catalog. For when the catalog can't be asked
  /// in time; owned sets still match by number.
  public func recognizedSetsOnly(_ recognized: [RecognizedItem], ownedSetNumbers: Set<String>) -> [SetCandidate] {
    let wholeSets = recognized.filter { $0.kind == .set && $0.confidence >= minimumConfidence }.prefix(3)
    return Self.rank(
      namedSets: wholeSets.map { ($0, Self.placeholder(for: $0)) },
      setsByPiece: [],
      ownedSetNumbers: ownedSetNumbers,
      limit: maximumCandidates
    )
  }

  /// A set the recognizer named, described from its own result.
  static func placeholder(for item: RecognizedItem) -> CatalogSet {
    CatalogSet(setNumber: item.itemID, name: item.name, theme: "", imageURL: item.imageURL)
  }

  /// Pure ranking, split out for tests.
  public static func rank(
    namedSets: [(item: RecognizedItem, set: CatalogSet)],
    setsByPiece: [(item: RecognizedItem, sets: [CatalogSet])],
    ownedSetNumbers: Set<String>,
    limit: Int
  ) -> [SetCandidate] {
    let owned = Set(ownedSetNumbers.map(OwnedSetMatcher.normalized))
    var byKey: [String: SetCandidate] = [:]
    var order: [String] = []

    func add(_ set: CatalogSet, score: Double, piece: String?, whole: Bool) {
      let key = OwnedSetMatcher.normalized(set.setNumber)
      if byKey[key] == nil {
        byKey[key] = SetCandidate(set: set, matchedPieces: [], matchedWholeSet: false, isOwned: owned.contains(key), score: 0)
        order.append(key)
      }
      // Guesses are alternatives: keep the best, never add them up.
      let best = max(byKey[key]?.score ?? 0, score)
      byKey[key]?.score = best
      if whole { byKey[key]?.matchedWholeSet = true }
      if let piece, byKey[key]?.matchedPieces.contains(piece) == false {
        byKey[key]?.matchedPieces.append(piece)
      }
    }

    for (item, set) in namedSets {
      // A set named outright beats any mix of pieces.
      add(set, score: 10 + item.confidence, piece: nil, whole: true)
    }
    for (item, sets) in setsByPiece {
      let weight = item.confidence * specificity(setCount: sets.count)
      for set in sets {
        add(set, score: weight, piece: item.name, whole: false)
      }
    }

    return order.compactMap { byKey[$0] }
      .sorted { lhs, rhs in
        let lhsScore = rankingScore(lhs), rhsScore = rankingScore(rhs)
        if lhsScore != rhsScore { return lhsScore > rhsScore }
        if lhs.matchedPieces.count != rhs.matchedPieces.count { return lhs.matchedPieces.count > rhs.matchedPieces.count }
        return lhs.set.name.localizedStandardCompare(rhs.set.name) == .orderedAscending
      }
      .prefix(limit)
      .map { $0 }
  }

  /// How much more an owned set counts. Loose pieces in a collection most
  /// likely came from a set in it, so an owned set wins a near tie, but a
  /// clearly better match elsewhere still comes first. Too small to lift a
  /// piece match above a set named outright, which scores 10 or more.
  public static let ownedBoost = 1.25

  /// The score candidates are sorted by: the match score, raised for sets
  /// in the collection.
  public static func rankingScore(_ candidate: SetCandidate) -> Double {
    candidate.isOwned ? candidate.score * ownedBoost : candidate.score
  }

  /// 1 for a piece found in a single set, falling slowly for pieces found in many.
  public static func specificity(setCount: Int) -> Double {
    guard setCount > 0 else { return 0 }
    return 1 / log2(Double(setCount) + 1)
  }
}

public nonisolated extension Array where Element == SetCandidate {
  /// Sets the collection has first, then the rest, each group in its
  /// ranked order, cut to `limit`. Rank with an uncut list
  /// (`SetFinder.maximumCandidates`) so the cut can't drop an owned set.
  public func ownedFirst(limit: Int) -> [SetCandidate] {
    Array((filter(\.isOwned) + filter { !$0.isOwned }).prefix(limit))
  }
}

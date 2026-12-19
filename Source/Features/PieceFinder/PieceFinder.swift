import Foundation
import NextBagKit

/// One guess for what a loose piece is: the part number to look up and a
/// name to show for it.
nonisolated struct PieceGuess: Hashable, Sendable {
  var partNumber: String
  var name: String
}

/// A set the user owns that has the piece.
nonisolated struct OwnedPieceMatch: Identifiable, Hashable, Sendable {
  /// The owned set's number, as the collection writes it.
  var setNumber: String
  /// The guesses for the piece that this set has, likeliest first.
  var matchedPieces: [String]

  /// The set number without its variant suffix, as `OwnedSetMatcher` compares them.
  var id: String { OwnedSetMatcher.normalized(setNumber) }
}

/// Answers "which of my sets is this piece from?": takes guesses for one
/// piece (from a photo or a typed part number) and finds the owned sets that
/// contain any of them. The guesses are alternatives for one piece, so sets
/// matching the likeliest guess come first. Works over `SetCatalog`, so it
/// is tested with a fake.
nonisolated struct PieceFinder: Sendable {
  var catalog: any SetCatalog
  /// How many guesses for the piece to look up. Each costs catalog requests.
  var maximumPieces = 3
  /// Guesses the recognizer is less sure of than this are skipped.
  var minimumConfidence = 0.25

  nonisolated struct Result: Equatable, Sendable {
    /// The guesses that were looked up, likeliest first.
    var searched: [PieceGuess]
    /// Owned sets that have the piece, those with the likeliest guess first.
    var matches: [OwnedPieceMatch]
    /// Guesses the catalog doesn't know at all.
    var unknownPieces: [PieceGuess] = []
    /// The catalog isn't set up (no key), so some guesses weren't looked up.
    var needsCatalog = false
    /// Rebrickable stopped answering partway, so some owned sets weren't checked.
    var isIncomplete = false
  }

  init(catalog: any SetCatalog, maximumPieces: Int = 3, minimumConfidence: Double = 0.25) {
    self.catalog = catalog
    self.maximumPieces = maximumPieces
    self.minimumConfidence = minimumConfidence
  }

  /// The parts from a recognizer's results worth looking up: parts it is
  /// reasonably sure of, likeliest first, each part once.
  func guesses(from recognized: [RecognizedItem]) -> [PieceGuess] {
    Self.guesses(from: recognized, minimumConfidence: minimumConfidence, limit: maximumPieces)
  }

  static func guesses(from recognized: [RecognizedItem], minimumConfidence: Double, limit: Int) -> [PieceGuess] {
    var seen = Set<String>()
    var result: [PieceGuess] = []
    for item in recognized.sorted(by: { $0.confidence > $1.confidence })
    where item.kind == .part && item.confidence >= minimumConfidence && result.count < limit {
      let number = item.itemID.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !number.isEmpty, seen.insert(number.lowercased()).inserted else { continue }
      let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
      result.append(PieceGuess(partNumber: number, name: name.isEmpty ? String(localized: "Part \(number)") : name))
    }
    return result
  }

  /// A guess from a part number the user typed, or nil when the text can't
  /// be a part number.
  static func typedGuess(_ text: String) -> PieceGuess? {
    guard let number = cleanedPartNumber(text) else { return nil }
    return PieceGuess(partNumber: number, name: String(localized: "Part \(number)"))
  }

  /// A typed part number, trimmed and without a leading "#". Nil when it is
  /// empty or has characters no part number has (spaces, slashes).
  static func cleanedPartNumber(_ text: String) -> String? {
    var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("#") {
      trimmed.removeFirst()
      trimmed = trimmed.trimmingCharacters(in: .whitespaces)
    }
    let forbidden: Set<Character> = ["/", "\\", "?", "#", "%", "&"]
    guard !trimmed.isEmpty,
          trimmed.count <= 40,
          !trimmed.contains(where: { $0.isWhitespace || forbidden.contains($0) })
    else { return nil }
    return trimmed
  }

  /// Looks up each guess (up to `maximumPieces`) and keeps the owned sets
  /// that contain it. A failed lookup for one guess doesn't throw away what
  /// the others found; an error is thrown only when no guess got an answer.
  /// `progress` hears how far the first guess has got through the owned
  /// sets; later guesses read the lists it saved, so they're quick.
  func ownedSets(
    for guesses: [PieceGuess],
    ownedSetNumbers: Set<String>,
    progress: OwnedSetMatcher.Progress? = nil
  ) async throws -> Result {
    let searched = Array(guesses.prefix(maximumPieces))
    guard !searched.isEmpty, !ownedSetNumbers.isEmpty else {
      return Result(searched: searched, matches: [])
    }

    let matcher = OwnedSetMatcher(catalog: catalog)
    var found: [(piece: PieceGuess, setNumbers: [String])] = []
    var unknown: [PieceGuess] = []
    var needsCatalog = false
    var isIncomplete = false
    var firstFailure: (any Error)?

    lookups: for (index, guess) in searched.enumerated() {
      do {
        let owned = try await matcher.ownedSets(
          containingPart: guess.partNumber,
          ownedSetNumbers: ownedSetNumbers,
          progress: index == 0 ? progress : nil
        )
        found.append((guess, owned.setNumbers))
        if owned.uncheckedCount > 0 { isIncomplete = true }
      } catch ServiceError.notFound {
        unknown.append(guess)
      } catch let error as ServiceError where error.isNotConfigured {
        needsCatalog = true
        // Every other lookup would fail the same way.
        break lookups
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        firstFailure = firstFailure ?? error
      }
    }

    if let firstFailure, found.isEmpty, unknown.isEmpty, !needsCatalog {
      throw firstFailure
    }
    return Result(
      searched: searched,
      matches: Self.combine(found),
      unknownPieces: unknown,
      needsCatalog: needsCatalog,
      isIncomplete: isIncomplete || firstFailure != nil
    )
  }

  /// Joins the owned sets found for each guess into one list: sets in the
  /// order the guesses came (likeliest first), each set once, with the names
  /// of every guess it has.
  static func combine(_ found: [(piece: PieceGuess, setNumbers: [String])]) -> [OwnedPieceMatch] {
    var byKey: [String: OwnedPieceMatch] = [:]
    var order: [String] = []
    for entry in found {
      for number in entry.setNumbers {
        let key = OwnedSetMatcher.normalized(number)
        if byKey[key] == nil {
          byKey[key] = OwnedPieceMatch(setNumber: number, matchedPieces: [])
          order.append(key)
        }
        if byKey[key]?.matchedPieces.contains(entry.piece.name) == false {
          byKey[key]?.matchedPieces.append(entry.piece.name)
        }
      }
    }
    return order.compactMap { byKey[$0] }
  }

  /// The owned items a match stands for. Someone can own two copies of a
  /// set, so a match can stand for more than one.
  static func owned<Item>(_ items: [Item], matching match: OwnedPieceMatch, setNumber: (Item) -> String) -> [Item] {
    items.filter { OwnedSetMatcher.normalized(setNumber($0)) == match.id }
  }
}

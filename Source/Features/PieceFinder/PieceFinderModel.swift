import Foundation
import NextBagKit
import Observation

/// Runs "which of my sets is this piece from?" for `PieceFinderView`: from a
/// photo (recognize the piece, then look it up) or from a typed part number.
@Observable
final class PieceFinderModel {
  enum Phase: Equatable { case idle, looking, finished }

  private(set) var phase = Phase.idle
  /// What the recognizer saw in the last photo, most likely first.
  private(set) var recognized: [RecognizedItem] = []
  /// The guesses for the piece that were looked up.
  private(set) var searched: [PieceGuess] = []
  /// Owned sets that have the piece.
  private(set) var matches: [OwnedPieceMatch] = []
  /// Something to tell the user when the search came up short.
  private(set) var message: String?
  /// Finding sets needs a Rebrickable key that isn't there or isn't accepted.
  private(set) var needsCatalogKey = false
  /// How many owned sets the search has checked, out of `setsToCheck`.
  /// The first search reads every set's parts list, so it can take a while.
  private(set) var setsChecked = 0
  private(set) var setsToCheck = 0
  /// Counts searches, so one that a newer search (or a reset) replaced stops writing.
  @ObservationIgnored private var generation = 0

  init() {}

  /// The pieces shown as "looks like", most likely first.
  var spottedPieces: [RecognizedItem] {
    Array(recognized.filter { $0.kind == .part }.prefix(3))
  }

  static let noOwnedSetsMessage = String(localized: "None of your sets has a set number yet, so there's nothing to check. Add the numbers to your sets first.")

  func reset() {
    generation += 1
    clear()
    phase = .idle
  }

  /// Recognizes the piece in a photo, then finds the owned sets that have it.
  func look(at imageData: Data, services: AppServices, ownedSetNumbers: Set<String>) async {
    let ticket = begin()
    defer { end(ticket) }
    guard !ownedSetNumbers.isEmpty else {
      message = Self.noOwnedSetsMessage
      return
    }

    let prepared = await Self.prepare(imageData)
    guard isCurrent(ticket) else { return }
    guard let upload = prepared else {
      message = String(localized: "That photo couldn't be read. Try another one.")
      return
    }

    let found: [RecognizedItem]
    do {
      found = try await services.partRecognizer.recognize(imageData: upload)
    } catch {
      if isCurrent(ticket) { message = PhotoSetLookup.describe(error) }
      return
    }
    guard isCurrent(ticket) else { return }
    recognized = found

    let finder = PieceFinder(catalog: services.catalog)
    let guesses = finder.guesses(from: found)
    guard !guesses.isEmpty else {
      message = found.isEmpty
        ? String(localized: "Nothing was recognized. Try one piece at a time, close up, on a plain background.")
        : String(localized: "That doesn't look like a single piece. Try one piece at a time, close up, on a plain background.")
      return
    }
    await find(guesses, with: finder, ownedSetNumbers: ownedSetNumbers, ticket: ticket, typed: false)
  }

  /// Finds the owned sets that have the part with this number.
  func search(partNumber text: String, services: AppServices, ownedSetNumbers: Set<String>) async {
    let ticket = begin()
    defer { end(ticket) }
    guard let guess = PieceFinder.typedGuess(text) else {
      message = String(localized: "Type a part number, like 3001 or 3069bpr0099.")
      return
    }
    guard !ownedSetNumbers.isEmpty else {
      message = Self.noOwnedSetsMessage
      return
    }
    await find([guess], with: PieceFinder(catalog: services.catalog), ownedSetNumbers: ownedSetNumbers, ticket: ticket, typed: true)
  }

  private func find(_ guesses: [PieceGuess], with finder: PieceFinder, ownedSetNumbers: Set<String>, ticket: Int, typed: Bool) async {
    do {
      let result = try await finder.ownedSets(for: guesses, ownedSetNumbers: ownedSetNumbers) { [weak self] checked, total in
        await self?.showProgress(checked: checked, of: total, ticket: ticket)
      }
      guard isCurrent(ticket) else { return }
      searched = result.searched
      matches = result.matches
      if result.needsCatalog {
        needsCatalogKey = true
        message = String(localized: "Add or check your Rebrickable key in Settings to see which of your sets have this piece.")
      } else if matches.isEmpty {
        message = Self.noMatchMessage(result, typed: typed)
      } else if result.isIncomplete {
        message = String(localized: "Rebrickable stopped answering before every set was checked, so more of your sets may have this piece. Try again in a minute.")
      }
    } catch {
      guard isCurrent(ticket) else { return }
      if let serviceError = error as? ServiceError, serviceError.isNotConfigured {
        needsCatalogKey = true
      }
      message = PhotoSetLookup.describe(error)
    }
  }

  /// What to say when no owned set has the piece.
  nonisolated static func noMatchMessage(_ result: PieceFinder.Result, typed: Bool) -> String {
    if !result.searched.isEmpty, result.unknownPieces.count == result.searched.count {
      return typed
        ? String(localized: "Rebrickable doesn't know part \(result.searched[0].partNumber). Check the number and try again.")
        : String(localized: "Rebrickable doesn't know this piece. Try another photo, or type its part number.")
    }
    if result.isIncomplete {
      return String(localized: "Rebrickable stopped answering before every set was checked, so this isn't a final answer. Try again in a minute.")
    }
    return String(localized: "None of your sets has this piece, in any color, as far as Rebrickable's parts lists show. Only sets with a set number are checked.")
  }

  // MARK: Steps

  private func begin() -> Int {
    generation += 1
    clear()
    phase = .looking
    return generation
  }

  private func end(_ ticket: Int) {
    if ticket == generation { phase = .finished }
  }

  private func showProgress(checked: Int, of total: Int, ticket: Int) {
    guard isCurrent(ticket) else { return }
    setsChecked = checked
    setsToCheck = total
  }

  private func isCurrent(_ ticket: Int) -> Bool {
    ticket == generation && !Task.isCancelled
  }

  private func clear() {
    recognized = []
    searched = []
    matches = []
    message = nil
    needsCatalogKey = false
    setsChecked = 0
    setsToCheck = 0
  }

  /// Shrinks the photo for upload off the main actor.
  @concurrent
  nonisolated private static func prepare(_ data: Data) async -> Data? {
    ImageDownscaler.jpeg(from: data, maxEdge: ImageDownscaler.recognitionEdge)
  }
}

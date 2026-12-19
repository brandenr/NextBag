import Foundation
import NextBagKit
import Observation

/// What a `CatalogListLoader` says when it has no list to show: one line
/// for each way a load can come up short. Busy and offline read the same
/// for every list.
nonisolated struct CatalogListWording: Sendable {
  /// The set has no number to look up.
  var noNumber: String
  /// The catalog sent an empty list.
  var empty: String
  /// The load was stopped before it finished.
  var cancelled: String
  var needsKey: String
  /// The catalog doesn't know the set.
  var notFound: String
  /// Anything else.
  var other: String

  /// A short, plain reason the list couldn't be loaded.
  func describe(_ error: any Error) -> String {
    switch ServiceFailure(error) {
    case .cancelled: cancelled
    case .offline, .unreachable: String(localized: "Couldn't reach Rebrickable. Check your connection and try again.")
    case .needsKey: needsKey
    case .notFound: notFound
    case .busy: String(localized: "Rebrickable is busy. Try again in a minute.")
    case .other: other
    }
  }
}

/// Loads one of a set's catalog lists (its parts, its minifigures) when
/// asked. Keeps what the catalog sent and a message to show when it
/// couldn't, and drops a load that a newer one replaced.
@Observable
final class CatalogListLoader<Item: Sendable> {
  enum Phase: Equatable {
    case idle
    case loading
    case loaded
    /// Nothing to show; `message` says why.
    case failed
  }

  private(set) var phase = Phase.idle
  /// The list as the catalog sent it.
  private(set) var items: [Item] = []
  /// The set number the list (or the failure) belongs to, as it was asked for.
  private(set) var setNumber: String?
  /// Something to tell the user when the list couldn't be shown.
  private(set) var message: String?
  /// The catalog isn't set up: the user needs to add a Rebrickable key.
  private(set) var needsCatalogKey = false
  let wording: CatalogListWording
  /// Counts loads, so one that a newer load replaced stops writing.
  @ObservationIgnored private var generation = 0

  init(wording: CatalogListWording) {
    self.wording = wording
  }

  /// Whether what this holds (a list, a failure or a load under way) is for
  /// the given set number. When it isn't, the view offers to load again.
  func isShowing(setNumber: String) -> Bool {
    guard let loaded = self.setNumber, phase != .idle else { return false }
    return OwnedSetMatcher.normalized(loaded) == OwnedSetMatcher.normalized(setNumber)
  }

  /// Loads the list for a set number with `fetch`.
  func load(setNumber: String, fetch: (String) async throws -> [Item]) async {
    generation += 1
    let current = generation
    let number = setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    self.setNumber = number
    items = []
    message = nil
    needsCatalogKey = false

    guard !number.isEmpty else {
      message = wording.noNumber
      phase = .failed
      return
    }

    phase = .loading
    do {
      let found = try await fetch(number)
      // A newer load (or another set) has taken over.
      guard current == generation else { return }
      items = found
      if found.isEmpty {
        message = wording.empty
        phase = .failed
      } else {
        phase = .loaded
      }
    } catch {
      guard current == generation else { return }
      if let serviceError = error as? ServiceError, serviceError.isNotConfigured {
        needsCatalogKey = true
      }
      message = wording.describe(error)
      phase = .failed
    }
  }
}

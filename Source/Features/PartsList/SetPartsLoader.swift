import Foundation
import NextBagKit
import Observation

/// Loads one set's parts list from the catalog when asked, for
/// `PartsListSection`. Keeps what the catalog sent and a message to show
/// when it couldn't.
@Observable
final class SetPartsLoader {
  enum Phase: Equatable {
    case idle
    case loading
    case loaded
    /// Nothing to show; `message` says why.
    case failed
  }

  private(set) var phase = Phase.idle
  /// The parts list as the catalog sent it, spare parts left out.
  private(set) var parts: [CatalogPart] = []
  /// The set number the parts (or the failure) belong to, as it was asked for.
  private(set) var setNumber: String?
  /// Something to tell the user when the list couldn't be shown.
  private(set) var message: String?
  /// The catalog isn't set up: the user needs to add a Rebrickable key.
  private(set) var needsCatalogKey = false
  /// Counts loads, so one that a newer load replaced stops writing.
  @ObservationIgnored private var generation = 0

  init() {}

  /// Whether what this holds (parts, a failure or a load under way) is for
  /// the given set number. When it isn't, the view offers to load again.
  func isShowing(setNumber: String) -> Bool {
    guard let loaded = self.setNumber, phase != .idle else { return false }
    return OwnedSetMatcher.normalized(loaded) == OwnedSetMatcher.normalized(setNumber)
  }

  func load(setNumber: String, catalog: any SetCatalog) async {
    generation += 1
    let current = generation
    let number = setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    self.setNumber = number
    parts = []
    message = nil
    needsCatalogKey = false

    guard !number.isEmpty else {
      message = String(localized: "Add the set's number to look up its parts.")
      phase = .failed
      return
    }

    phase = .loading
    do {
      let found = try await catalog.parts(inSet: number)
      // A newer load (or another set) has taken over.
      guard current == generation else { return }
      parts = found
      if found.isEmpty {
        message = String(localized: "Rebrickable lists no parts for this set.")
        phase = .failed
      } else {
        phase = .loaded
      }
    } catch {
      guard current == generation else { return }
      if let serviceError = error as? ServiceError, serviceError.isNotConfigured {
        needsCatalogKey = true
      }
      message = Self.describe(error)
      phase = .failed
    }
  }

  /// A short, plain reason a parts list couldn't be loaded.
  nonisolated static func describe(_ error: any Error) -> String {
    switch ServiceFailure(error) {
    case .cancelled:
      String(localized: "The parts list didn't finish loading. Try again.")
    case .offline, .unreachable:
      String(localized: "Couldn't reach Rebrickable. Check your connection and try again.")
    case .needsKey:
      String(localized: "Add or check your Rebrickable key in Settings to see this set's parts.")
    case .notFound:
      String(localized: "Rebrickable has no parts list for this set number.")
    case .busy:
      String(localized: "Rebrickable is busy. Try again in a minute.")
    case .other:
      String(localized: "The parts list couldn't be loaded this time. Try again.")
    }
  }
}

import Foundation
import NextBagKit
import Observation

/// Finds a set's instruction booklets for `InstructionsSection`. Holds where
/// the lookup stands, so the section only draws it.
@Observable
final class InstructionsLookup {
  enum Phase: Equatable {
    case idle
    case loading
    case loaded([InstructionBooklet])
    /// Something to tell the user, such as no booklets or no connection.
    case failed(String)
    /// There's no Brickset key, or Brickset turned it down.
    case needsKey
  }

  private(set) var phase = Phase.idle
  /// The set number `phase` belongs to. The section can stay on screen
  /// while the page switches sets, so another number reads as idle.
  private(set) var setNumber: String?
  /// Counts lookups, so one that a newer lookup (or a reset) replaced stops writing.
  @ObservationIgnored private var generation = 0

  /// Where the lookup stands for this set number.
  func currentPhase(for setNumber: String) -> Phase {
    self.setNumber == setNumber ? phase : .idle
  }

  func reset() {
    generation += 1
    phase = .idle
    setNumber = nil
  }

  func load(setNumber: String, from provider: any InstructionsProvider) async {
    generation += 1
    let lookup = generation
    self.setNumber = setNumber
    phase = .loading
    do {
      let booklets = try await provider.booklets(forSet: setNumber)
      guard lookup == generation else { return }
      phase = booklets.isEmpty
        ? .failed(String(localized: "Brickset has no instructions for this set yet."))
        : .loaded(booklets)
    } catch {
      guard lookup == generation else { return }
      if (error as? ServiceError)?.isNotConfigured == true {
        phase = .needsKey
      } else {
        phase = .failed(Self.describe(error))
      }
    }
  }

  nonisolated static func describe(_ error: any Error) -> String {
    switch ServiceFailure(error) {
    case .offline, .unreachable:
      String(localized: "Couldn't reach Brickset. Check your connection and try again.")
    case .needsKey:
      String(localized: "Add or check your Brickset key in Settings to find instructions.")
    case .notFound:
      String(localized: "Brickset doesn't list this set number.")
    case .busy:
      String(localized: "Brickset's daily limit for your key is used up. Try again tomorrow.")
    case .cancelled, .other:
      String(localized: "The instructions couldn't be loaded this time. Try again.")
    }
  }
}

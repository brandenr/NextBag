import Foundation
import NextBagKit
import Observation

/// Runs a photo lookup for the add-set form and the photo matches page:
/// recognize what the photo shows, then find the sets it could be from
/// (`PhotoSetSearch`). Holds the photo so it can be saved with a new set.
@Observable
final class PhotoSetLookup {
  enum Phase { case idle, looking, finished }

  private(set) var phase = Phase.idle
  /// The photo, shrunk for storage, ready to keep with the new set.
  private(set) var photoData: Data?
  private(set) var recognized: [RecognizedItem] = []
  private(set) var candidates: [SetCandidate] = []
  /// Something to tell the user when the lookup came up short.
  private(set) var message: String?
  /// The pieces were recognized but finding their sets needs a Rebrickable key.
  private(set) var needsCatalogKey = false
  /// Counts lookups, so one that a newer lookup replaced stops writing.
  @ObservationIgnored private var generation = 0
  /// Lists the collection's sets first (the photo matches page), ranking
  /// every match before the usual cut so an owned set is never dropped.
  @ObservationIgnored private let ownedFirst: Bool

  init(ownedFirst: Bool = false) {
    self.ownedFirst = ownedFirst
  }

  /// The pieces shown as "spotted", most likely first.
  var spottedPieces: [RecognizedItem] {
    Array(recognized.filter { $0.kind == .part }.prefix(3))
  }

  func reset() {
    phase = .idle
    photoData = nil
    recognized = []
    candidates = []
    message = nil
    needsCatalogKey = false
  }

  func look(at imageData: Data, services: AppServices, ownedSetNumbers: Set<String>) async {
    reset()
    phase = .looking
    // A newer lookup (or a cancel) supersedes this one: once it has, this
    // one stops writing, so it can't put back an old photo or message.
    generation += 1
    let lookup = generation
    var isCurrent: Bool { lookup == self.generation && !Task.isCancelled }
    defer { if lookup == self.generation { self.phase = .finished } }

    let prepared = await Self.prepare(imageData)
    guard isCurrent else { return }
    photoData = prepared.stored
    guard let upload = prepared.upload else {
      message = String(localized: "That photo couldn't be read. Try another one.")
      return
    }

    let search = ownedFirst
      ? PhotoSetSearch(services: services).rankingEveryMatch()
      : PhotoSetSearch(services: services)
    let found: [RecognizedItem]
    do {
      found = try await search.recognize(upload: upload)
    } catch {
      if isCurrent { message = Self.describe(error) }
      return
    }
    guard isCurrent else { return }
    recognized = found
    guard !recognized.isEmpty else {
      message = String(localized: "Nothing was recognized. Try one piece at a time, close up, on a plain background.")
      return
    }

    let result = await search.findSets(for: found, ownedSetNumbers: ownedSetNumbers)
    guard isCurrent else { return }
    candidates = ownedFirst
      ? result.candidates.ownedFirst(limit: SetFinder.defaultMaximumCandidates)
      : result.candidates
    if let failure = result.findFailure {
      message = Self.describe(failure)
    } else if result.needsCatalog {
      needsCatalogKey = true
      message = String(localized: "Add or check your Rebrickable key to see which sets these pieces come from.")
    } else if candidates.isEmpty {
      message = String(localized: "No sets turned up for these pieces. Printed pieces and stickers narrow it down best.")
    }
  }

  /// Shrinks the photo off the main actor: a small copy to upload and a
  /// larger one to keep.
  @concurrent
  nonisolated private static func prepare(_ data: Data) async -> (upload: Data?, stored: Data?) {
    (
      ImageDownscaler.jpeg(from: data, maxEdge: ImageDownscaler.recognitionEdge),
      ImageDownscaler.jpeg(from: data, maxEdge: ImageDownscaler.storageEdge)
    )
  }

  nonisolated static func describe(_ error: any Error) -> String {
    switch ServiceFailure(error) {
    case .offline, .unreachable:
      String(localized: "Couldn't reach the lookup service. Check your connection and try again.")
    case .needsKey:
      String(localized: "Add or check your Rebrickable key in Settings to look up sets.")
    case .busy:
      String(localized: "The lookup service is busy. Try again in a minute.")
    case .notFound:
      String(localized: "That set wasn't found in the catalog.")
    case .cancelled, .other:
      String(localized: "The lookup didn't work this time. Try again.")
    }
  }
}

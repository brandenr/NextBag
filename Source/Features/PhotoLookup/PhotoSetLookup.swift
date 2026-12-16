import Foundation
import Observation

/// Runs a photo lookup for the add-set form: recognize what the photo shows,
/// then find the sets it could be from. Holds the photo so it can be saved
/// with the new set.
@MainActor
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
    defer { phase = .finished }

    let prepared = await Self.prepare(imageData)
    photoData = prepared.stored
    guard let upload = prepared.upload else {
      message = "That photo couldn't be read. Try another one."
      return
    }

    do {
      recognized = try await services.partRecognizer.recognize(imageData: upload)
    } catch {
      message = Self.describe(error)
      return
    }
    guard !Task.isCancelled else { return }
    guard !recognized.isEmpty else {
      message = "Nothing was recognized. Try one piece at a time, close up, on a plain background."
      return
    }

    do {
      let result = try await SetFinder(catalog: services.catalog).candidates(for: recognized, ownedSetNumbers: ownedSetNumbers)
      candidates = result.candidates
      if result.needsCatalog {
        needsCatalogKey = true
        message = "Add your Rebrickable key to see which sets these pieces come from."
      } else if candidates.isEmpty {
        message = "No sets turned up for these pieces. Printed pieces and stickers narrow it down best."
      }
    } catch {
      message = Self.describe(error)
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
    if error is URLError {
      return "Couldn't reach the lookup service. Check your connection and try again."
    }
    switch error as? ServiceError {
    case .notConfigured:
      return "Add your Rebrickable key in Settings to look up sets."
    case .badResponse(statusCode: 429):
      return "The lookup service is busy. Try again in a minute."
    case .notFound:
      return "That set wasn't found in the catalog."
    default:
      return "The lookup didn't work this time. Try again."
    }
  }
}

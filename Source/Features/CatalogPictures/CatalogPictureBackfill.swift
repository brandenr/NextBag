import Foundation
import Observation

/// A set the backfill can give a picture: `LegoSet` in the app, a plain
/// class in tests.
protocol CatalogPictureTarget: AnyObject {
  var setNumber: String { get }
  /// Read again just before each lookup, since sync or the user may have
  /// added a photo while the backfill ran.
  var needsCatalogPicture: Bool { get }
  /// Saves the picture with the set. False when the set is gone; throws
  /// when the save fails, so the run counts only pictures that were kept.
  func attachCatalogPicture(_ jpeg: Data) throws -> Bool
}

/// Fills in missing set pictures from the catalog, one set at a time, with
/// progress and a way to stop. Lives for the whole app, so it keeps going
/// when Settings closes.
@MainActor
@Observable
final class CatalogPictureBackfill {
  struct Summary: Equatable, Sendable {
    var added = 0
    /// The catalog had no such set, or no picture of it.
    var notFound = 0
    /// Something went wrong for this set only (a bad download, say).
    var failed = 0
  }

  /// Why a run ended before its last set.
  enum StopReason: Equatable, Sendable {
    case cancelled
    /// There's no Rebrickable key, or Rebrickable turned it down.
    case needsKey
    /// Rebrickable kept answering "too many requests".
    case busy
    case offline
  }

  enum Phase: Equatable {
    case idle
    case running(done: Int, total: Int)
    case finished(Summary)
    case stopped(Summary, StopReason)
  }

  private(set) var phase = Phase.idle
  /// Pause between lookups. Rebrickable allows about one request a second,
  /// and each set is one or two; its client retries a 429 on top of this.
  private let pace: Duration
  @ObservationIgnored private var task: Task<Void, Never>?

  init(pace: Duration = .seconds(1)) {
    self.pace = pace
  }

  var isRunning: Bool {
    if case .running = phase { return true }
    return false
  }

  /// How many of these sets a run would look up.
  static func missingCount(in targets: [any CatalogPictureTarget]) -> Int {
    targets.count(where: \.needsCatalogPicture)
  }

  /// Starts fetching pictures for every set that needs one. Does nothing
  /// while a run is going.
  func start(_ targets: [any CatalogPictureTarget], source: any SetPictureSource) {
    guard !isRunning else { return }
    let queue = targets.filter(\.needsCatalogPicture)
    phase = .running(done: 0, total: queue.count)
    task = Task { await run(queue, source: source) }
  }

  func cancel() {
    task?.cancel()
  }

  /// Waits for the current run to end. For tests and previews.
  func waitUntilDone() async {
    await task?.value
  }

  private func run(_ queue: [any CatalogPictureTarget], source: any SetPictureSource) async {
    var summary = Summary()
    var lookedUpBefore = false
    for (index, target) in queue.enumerated() {
      guard !Task.isCancelled else { return stop(summary, .cancelled) }
      // Skip sets that got a photo meanwhile, without spending a lookup.
      if target.needsCatalogPicture {
        if lookedUpBefore, pace > .zero {
          do { try await Task.sleep(for: pace) } catch { return stop(summary, .cancelled) }
        }
        lookedUpBefore = true
        do {
          let requested = target.setNumber
          let jpeg = try await source.picture(forSetNumber: requested)
          // Keep a picture that arrived even if the run was cancelled meanwhile,
          // but not one for a number the set no longer has. A later fill
          // fetches the picture for the new number.
          if target.setNumber == requested, target.needsCatalogPicture,
             try target.attachCatalogPicture(jpeg) {
            summary.added += 1
          }
        } catch {
          if let reason = Self.stopReason(for: error) { return stop(summary, reason) }
          if error as? ServiceError == .notFound {
            summary.notFound += 1
          } else {
            summary.failed += 1
          }
        }
      }
      phase = .running(done: index + 1, total: queue.count)
    }
    phase = .finished(summary)
  }

  private func stop(_ summary: Summary, _ reason: StopReason) {
    phase = .stopped(summary, reason)
  }

  /// Errors that would fail every remaining set the same way end the run;
  /// anything else counts against one set.
  nonisolated static func stopReason(for error: any Error) -> StopReason? {
    if error is CancellationError { return .cancelled }
    if let urlError = error as? URLError {
      switch urlError.code {
      case .cancelled: return .cancelled
      case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost:
        return .offline
      default: return nil
      }
    }
    switch error as? ServiceError {
    case .notConfigured: return .needsKey
    case .badResponse(statusCode: 429): return .busy
    default: return nil
    }
  }

  /// What to tell the user about a run.
  nonisolated static func message(for phase: Phase) -> String? {
    switch phase {
    case .idle:
      return nil
    case .running(let done, let total):
      return "Fetching pictures: \(done) of \(total)"
    case .finished(let summary):
      if summary == Summary() { return "Every set with a number already has a picture." }
      return describe(summary)
    case .stopped(let summary, let reason):
      let soFar = summary.added > 0 ? " " + pictures(summary.added) + " added so far." : ""
      switch reason {
      case .cancelled: return "Stopped." + soFar
      case .needsKey: return "Add your Rebrickable key to fetch pictures." + soFar
      case .busy: return "Rebrickable is busy. Try again in a minute." + soFar
      case .offline: return "Couldn't reach Rebrickable. Check your connection and try again." + soFar
      }
    }
  }

  private nonisolated static func describe(_ summary: Summary) -> String {
    var parts = ["\(pictures(summary.added)) added."]
    if summary.notFound > 0 {
      parts.append(summary.notFound == 1 ? "1 set wasn't in the catalog." : "\(summary.notFound) sets weren't in the catalog.")
    }
    if summary.failed > 0 {
      parts.append(summary.failed == 1 ? "1 picture couldn't be downloaded." : "\(summary.failed) pictures couldn't be downloaded.")
    }
    return parts.joined(separator: " ")
  }

  private nonisolated static func pictures(_ count: Int) -> String {
    count == 1 ? "1 picture" : "\(count) pictures"
  }
}

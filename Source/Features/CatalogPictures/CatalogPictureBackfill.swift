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

/// Fills in missing set pictures from the catalog, several downloads at a
/// time, with progress and a way to stop. Lives for the whole app, so it keeps going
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
  /// Pause between starting lookups. Rebrickable allows about one request a
  /// second; its client retries a 429 on top of this. The picture downloads
  /// come from its image server and overlap, so a slow one doesn't hold up
  /// the next lookup.
  private let pace: Duration
  /// Most sets fetched at once.
  private let maxConcurrent: Int
  @ObservationIgnored private var task: Task<Void, Never>?

  init(pace: Duration = .seconds(1), maxConcurrent: Int = 4) {
    self.pace = pace
    self.maxConcurrent = max(1, maxConcurrent)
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

  /// One set's lookup and download, done away from the main actor.
  private struct Fetched: Sendable {
    let index: Int
    /// The set number the picture was fetched for.
    let requested: String
    let result: Result<Data, any Error>
  }

  private func run(_ queue: [any CatalogPictureTarget], source: any SetPictureSource) async {
    var summary = Summary()
    var done = 0
    var stopReason: StopReason?

    await withTaskGroup(of: Fetched.self) { group in
      var nextIndex = 0
      var running = 0
      var startedOne = false

      while stopReason == nil {
        // Start lookups while there's room, paced for the catalog.
        while running < maxConcurrent, nextIndex < queue.count {
          if Task.isCancelled { stopReason = .cancelled; break }
          let index = nextIndex
          nextIndex += 1
          let target = queue[index]
          // Skip sets that got a photo meanwhile, without spending a lookup.
          guard target.needsCatalogPicture else {
            done += 1
            phase = .running(done: done, total: queue.count)
            continue
          }
          if startedOne, pace > .zero {
            do { try await Task.sleep(for: pace) } catch { stopReason = .cancelled; break }
          }
          startedOne = true
          let requested = target.setNumber
          group.addTask {
            do {
              return Fetched(index: index, requested: requested, result: .success(try await source.picture(forSetNumber: requested)))
            } catch {
              return Fetched(index: index, requested: requested, result: .failure(error))
            }
          }
          running += 1
        }
        guard stopReason == nil, let fetched = await group.next() else { break }
        running -= 1
        switch fetched.result {
        case .success(let jpeg):
          keep(jpeg, for: queue[fetched.index], requested: fetched.requested, in: &summary)
        case .failure(let error):
          if let reason = Self.stopReason(for: error) {
            stopReason = reason
          } else if error as? ServiceError == .notFound {
            summary.notFound += 1
          } else {
            summary.failed += 1
          }
        }
        done += 1
        phase = .running(done: done, total: queue.count)
      }

      guard stopReason != nil else { return }
      // Stopping: cancel what's still downloading, but keep any picture
      // that arrives anyway.
      group.cancelAll()
      for await fetched in group {
        if case .success(let jpeg) = fetched.result {
          keep(jpeg, for: queue[fetched.index], requested: fetched.requested, in: &summary)
        }
      }
    }

    if let stopReason {
      stop(summary, stopReason)
    } else {
      phase = .finished(summary)
    }
  }

  /// Saves a picture that arrived, even if the run was cancelled meanwhile,
  /// but not one for a number the set no longer has. A later fill fetches
  /// the picture for the new number.
  private func keep(_ jpeg: Data, for target: any CatalogPictureTarget, requested: String, in summary: inout Summary) {
    guard target.setNumber == requested, target.needsCatalogPicture else { return }
    do {
      if try target.attachCatalogPicture(jpeg) { summary.added += 1 }
    } catch {
      summary.failed += 1
    }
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

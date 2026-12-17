import Foundation
import NextBagKit
import Observation

/// Fills in what sets are missing from the catalogs (pictures, empty details
/// such as the piece count, and instruction links), several sets at a time,
/// with progress and a way to stop. Lives for the whole app, so it keeps going
/// when Settings closes.
@Observable
final class CatalogPictureBackfill {
  nonisolated struct Summary: Equatable, Sendable {
    /// Sets that got something new.
    var added = 0
    /// The catalog had no such set, or nothing new for it.
    var notFound = 0
    /// Something went wrong for this set only (a bad download, say).
    var failed = 0
  }

  /// Why a run ended before its last set.
  nonisolated enum StopReason: Equatable, Sendable {
    case cancelled
    /// There's no Rebrickable key, or Rebrickable turned it down.
    case needsKey
    /// Rebrickable kept answering "too many requests".
    case busy
    case offline
  }

  nonisolated enum Phase: Equatable {
    case idle
    case running(done: Int, total: Int)
    case finished(Summary)
    case stopped(Summary, StopReason)
  }

  private(set) var phase = Phase.idle
  /// The service that stopped the last run, for its message.
  private(set) var stoppedBy = "Rebrickable"
  /// Pause between starting lookups. Rebrickable allows about one request a
  /// second; its client retries a 429 on top of this. The picture downloads
  /// come from its image server and overlap, so a slow one doesn't hold up
  /// the next lookup.
  private let pace: Duration
  /// Most sets fetched at once.
  private let maxConcurrent: Int
  /// Sets the catalogs had nothing for lately, left out of the count and
  /// the runs for a while.
  @ObservationIgnored let memo: CatalogLookupMemo
  @ObservationIgnored private var task: Task<Void, Never>?

  init(pace: Duration = .seconds(1), maxConcurrent: Int = 4, memo: CatalogLookupMemo = CatalogLookupMemo()) {
    self.pace = pace
    self.maxConcurrent = max(1, maxConcurrent)
    self.memo = memo
  }

  var isRunning: Bool {
    if case .running = phase { return true }
    return false
  }

  /// How many of these sets a run would look up for what `available` covers.
  func missingCount(in targets: [any CatalogPictureTarget], available: CatalogNeeds = .picture) -> Int {
    targets.count { !memo.lookupNeeds(for: $0, available: available).isEmpty }
  }

  /// Starts filling every set that needs something `available` covers
  /// (pictures and details need a Rebrickable key, instructions a Brickset
  /// key). Does nothing while a run is going.
  func start(_ targets: [any CatalogPictureTarget], source: any SetPictureSource, available: CatalogNeeds = .picture) {
    guard !isRunning, !available.isEmpty else { return }
    let queue = targets.filter { !memo.lookupNeeds(for: $0, available: available).isEmpty }
    phase = .running(done: 0, total: queue.count)
    stoppedBy = "Rebrickable"
    task = Task { await run(queue, source: source, available: available) }
  }

  func cancel() {
    task?.cancel()
  }

  /// Waits for the current run to end. For tests and previews.
  func waitUntilDone() async {
    await task?.value
  }

  /// One set's lookup and download, done away from the main actor.
  private nonisolated struct Fetched: Sendable {
    let index: Int
    /// The set number the lookup was for.
    let requested: String
    /// What it asked for.
    let needs: CatalogNeeds
    let result: Result<CatalogFill, any Error>
  }

  private func run(_ queue: [any CatalogPictureTarget], source: any SetPictureSource, available: CatalogNeeds) async {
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
          // Skip sets filled in meanwhile, without spending a lookup.
          let needs = memo.lookupNeeds(for: target, available: available)
          guard !needs.isEmpty else {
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
              return Fetched(index: index, requested: requested, needs: needs, result: .success(try await source.fill(forSetNumber: requested, needs: needs)))
            } catch {
              return Fetched(index: index, requested: requested, needs: needs, result: .failure(error))
            }
          }
          running += 1
        }
        guard stopReason == nil, let fetched = await group.next() else { break }
        running -= 1
        switch fetched.result {
        case .success(let fill):
          keep(fill, for: queue[fetched.index], requested: fetched.requested, needs: fetched.needs, in: &summary)
        case .failure(let error):
          if let reason = Self.stopReason(for: error) {
            stopReason = reason
            if error is CatalogPictureFetcher.InstructionsServiceError { stoppedBy = "Brickset" }
          } else if error as? ServiceError == .notFound {
            summary.notFound += 1
            if !fetched.needs.isDisjoint(with: CatalogLookupMemo.covers) {
              memo.record(fetched.requested, stillNeeds: fetched.needs)
            }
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
        if case .success(let fill) = fetched.result {
          keep(fill, for: queue[fetched.index], requested: fetched.requested, needs: fetched.needs, in: &summary)
        }
      }
    }

    if let stopReason {
      stop(summary, stopReason)
    } else {
      phase = .finished(summary)
    }
  }

  /// Saves what arrived, even if the run was cancelled meanwhile, but not
  /// for a number the set no longer has. A later fill looks up the new number.
  /// A set still lacking the picture or details it asked for rests until
  /// the memo's wait ends, unless the picture only failed to download.
  private func keep(_ fill: CatalogFill, for target: any CatalogPictureTarget, requested: String, needs: CatalogNeeds, in summary: inout Summary) {
    guard target.setNumber == requested else { return }
    // An instructions-only lookup says nothing about the picture or details.
    let asksCatalog = !needs.isDisjoint(with: CatalogLookupMemo.covers)
    guard !target.catalogNeeds.isEmpty else {
      if asksCatalog { memo.record(requested, stillNeeds: []) }
      return
    }
    do {
      if try target.applyCatalogFill(fill) { summary.added += 1 }
      if asksCatalog, !fill.pictureDownloadFailed {
        memo.record(requested, stillNeeds: target.catalogNeeds.intersection(needs))
      }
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
    if let wrapped = error as? CatalogPictureFetcher.InstructionsServiceError {
      return stopReason(for: wrapped.underlying)
    }
    return switch ServiceFailure(error) {
    case .cancelled: .cancelled
    case .offline: .offline
    case .needsKey: .needsKey
    case .busy: .busy
    case .unreachable, .notFound, .other: nil
    }
  }

  /// What to tell the user about a run.
  /// `service` names who stopped a run: Rebrickable unless the run's
  /// `stoppedBy` says otherwise.
  nonisolated static func message(for phase: Phase, service: String = "Rebrickable") -> String? {
    switch phase {
    case .idle:
      return nil
    case .running(let done, let total):
      return String(localized: "Filling in sets: \(done) of \(total)")
    case .finished(let summary):
      if summary == Summary() { return String(localized: "Every set with a number is already filled in.") }
      return describe(summary)
    case .stopped(let summary, let reason):
      let soFar = summary.added > 0 ? " " + String(localized: "\(summary.added) sets filled in so far.") : ""
      switch reason {
      case .cancelled: return String(localized: "Stopped.") + soFar
      case .needsKey: return String(localized: "Add your \(service) key to fill in sets.") + soFar
      case .busy: return String(localized: "\(service) is busy. Try again in a minute.") + soFar
      case .offline: return String(localized: "Couldn't reach \(service). Check your connection and try again.") + soFar
      }
    }
  }

  private nonisolated static func describe(_ summary: Summary) -> String {
    var parts = [String(localized: "\(summary.added) sets filled in.")]
    if summary.notFound > 0 {
      parts.append(String(localized: "\(summary.notFound) sets weren't in the catalog."))
    }
    if summary.failed > 0 {
      parts.append(String(localized: "\(summary.failed) sets couldn't be filled in."))
    }
    return parts.joined(separator: " ")
  }
}

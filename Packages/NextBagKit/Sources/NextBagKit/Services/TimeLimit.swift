import Foundation
import Synchronization

/// Gives a piece of async work a deadline, for callers that must answer
/// quickly (Visual Intelligence waits on its results) and would rather show
/// less than show nothing.
public nonisolated enum TimeLimit {
  /// The operation's result, or nil when it didn't finish within `limit`.
  /// When time runs out the operation is cancelled and left to wind down on
  /// its own: the answer doesn't wait for work that ignores cancellation
  /// (such as a shared request another caller started). An error the
  /// operation throws before the deadline is rethrown, and cancelling the
  /// caller throws `CancellationError`.
  public static func run<T: Sendable>(
    _ limit: Duration,
    _ operation: @escaping @Sendable () async throws -> T
  ) async throws -> T? {
    let race = Race<T>()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        race.start(continuation)
        let work = Task {
          do {
            race.finish(.success(try await operation()))
          } catch {
            race.finish(.failure(error))
          }
        }
        let timer = Task {
          do {
            try await Task.sleep(for: limit)
          } catch {
            return  // Cancelled: something else answered first.
          }
          race.finish(.success(nil))
        }
        race.track(work, timer)
      }
    } onCancel: {
      race.finish(.failure(CancellationError()))
    }
  }
}

nonisolated extension TimeLimit {
  /// `run` for work that can't throw: nil when time ran out or the caller
  /// was cancelled.
  public static func runOrNil<T: Sendable>(_ limit: Duration, _ operation: @escaping @Sendable () async -> T) async -> T? {
    do {
      return try await run(limit, operation)
    } catch {
      return nil
    }
  }
}

/// The first of the operation, the timer and the caller's cancellation to
/// finish answers; the others are cancelled and ignored.
private nonisolated final class Race<T: Sendable>: Sendable {
  private struct State {
    var continuation: CheckedContinuation<T?, any Error>?
    var outcome: Result<T?, any Error>?
    var tasks: [Task<Void, Never>] = []
  }

  private let state = Mutex(State())

  func start(_ continuation: CheckedContinuation<T?, any Error>) {
    // The caller can be cancelled before the continuation exists.
    let early = state.withLock { state -> Result<T?, any Error>? in
      if let outcome = state.outcome { return outcome }
      state.continuation = continuation
      return nil
    }
    if let early { continuation.resume(with: early) }
  }

  func track(_ tasks: Task<Void, Never>...) {
    let finished = state.withLock { state -> Bool in
      if state.outcome != nil { return true }
      state.tasks = tasks
      return false
    }
    if finished { tasks.forEach { $0.cancel() } }
  }

  func finish(_ outcome: Result<T?, any Error>) {
    let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T?, any Error>?, [Task<Void, Never>]) in
      guard state.outcome == nil else { return (nil, []) }
      state.outcome = outcome
      let taken = (state.continuation, state.tasks)
      state.continuation = nil
      state.tasks = []
      return taken
    }
    tasks.forEach { $0.cancel() }
    continuation?.resume(with: outcome)
  }
}

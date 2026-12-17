import Foundation

/// Gives a piece of async work a deadline, for callers that must answer
/// quickly (Visual Intelligence waits on its results) and would rather show
/// less than show nothing.
public nonisolated enum TimeLimit {
  /// The operation's result, or nil when it didn't finish within `limit`.
  /// The operation is cancelled when time runs out; an error it throws
  /// before then is rethrown.
  public static func run<T: Sendable>(
    _ limit: Duration,
    _ operation: @escaping @Sendable () async throws -> T
  ) async throws -> T? {
    try await withThrowingTaskGroup(of: T?.self) { group in
      group.addTask { try await operation() }
      group.addTask {
        try await Task.sleep(for: limit)
        return nil
      }
      defer { group.cancelAll() }
      return try await group.next() ?? nil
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

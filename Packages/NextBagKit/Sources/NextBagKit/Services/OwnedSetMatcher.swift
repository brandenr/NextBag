import Foundation
import os

/// Answers "which of my sets could this piece be from?" by reading each
/// owned set's own parts list, so a piece in any color is found (issue 33).
/// Pure logic over the protocols, so it works with any catalog and is tested
/// with a fake.
public nonisolated struct OwnedSetMatcher: Sendable {
  /// Reports how many owned sets have been checked, out of how many.
  public typealias Progress = @Sendable (_ checked: Int, _ total: Int) async -> Void

  /// The owned sets found to have a part.
  public nonisolated struct Matches: Equatable, Sendable {
    /// Owned set numbers as they were given.
    public var setNumbers: [String]
    /// Owned sets left unchecked because the catalog stopped answering, so
    /// more of them may have the part.
    public var uncheckedCount: Int

    public init(setNumbers: [String], uncheckedCount: Int = 0) {
      self.setNumbers = setNumbers
      self.uncheckedCount = uncheckedCount
    }
  }

  public var catalog: any SetCatalog

  public init(catalog: any SetCatalog) {
    self.catalog = catalog
  }

  /// The owned set numbers whose parts lists have the part, as they were
  /// given and in number order. Each owned set's list is read (a cached
  /// catalog makes later searches quick); a set the catalog has no list for
  /// is skipped. A set whose list can't be read, or every set left once the
  /// catalog stops answering (busy, offline), is counted as unchecked and
  /// looked for in the catalog's own list of sets with the part, which may
  /// cover only the part's commonest colors. If that fails too and nothing
  /// was found, the failure is thrown, so a search cut short never reads as
  /// "none of your sets".
  /// Throws `ServiceError.notFound` for a part the catalog doesn't know.
  public func ownedSets(
    containingPart partNumber: String,
    ownedSetNumbers: Set<String>,
    progress: Progress? = nil
  ) async throws -> Matches {
    let part = try await catalog.catalogPartNumber(for: partNumber)
    let owned = Self.oneNumberPerSet(ownedSetNumbers)
    var found: [String] = []
    var unchecked: [String] = []
    var firstFailure: (any Error)?
    var stopped = false

    for (index, number) in owned.enumerated() {
      if stopped {
        unchecked.append(number)
        continue
      }
      do {
        let parts = try await catalog.parts(inSet: number)
        if parts.contains(where: { Self.isSamePart($0.partNumber, part) }) {
          found.append(number)
        }
      } catch {
        switch ServiceFailure(error) {
        case .cancelled: throw CancellationError()
        case .needsKey: throw error
        // No parts list, so the catalog can't list the set as having the part either.
        case .notFound: break
        case let failure:
          Self.logger.error("Couldn't read the parts list of \(number, privacy: .public): \(error.localizedDescription, privacy: .public)")
          unchecked.append(number)
          firstFailure = firstFailure ?? error
          // Busy or offline: every later set would fail the same way.
          stopped = failure.stopsEverySet
        }
      }
      await progress?(index + 1, owned.count)
    }

    guard let firstFailure, !unchecked.isEmpty else { return Matches(setNumbers: found) }
    // The catalog's own list of sets with the part covers only its commonest
    // colors, so the sets left stay counted as unchecked either way.
    let byKey = Dictionary(unchecked.map { (Self.normalized($0), $0) }, uniquingKeysWith: { first, _ in first })
    do {
      for set in try await catalog.sets(containingPart: part) {
        if let number = byKey[Self.normalized(set.setNumber)] { found.append(number) }
      }
    } catch {
      if ServiceFailure(error) == .cancelled { throw CancellationError() }
      Self.logger.error("Couldn't check the sets left: \(error.localizedDescription, privacy: .public)")
      // Unchecked sets may have the part, so an empty answer would mislead.
      if found.isEmpty { throw firstFailure }
    }
    let order = Dictionary(owned.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    let sorted = Set(found).sorted { order[$0, default: .max] < order[$1, default: .max] }
    return Matches(setNumbers: sorted, uncheckedCount: unchecked.count)
  }

  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "PieceFinder")

  /// One number for each set, as given, in number order: "75316" and
  /// "75316-1" name the same set, so only one is read.
  static func oneNumberPerSet(_ numbers: Set<String>) -> [String] {
    var seen = Set<String>()
    return numbers
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
      .filter { !$0.isEmpty && seen.insert(normalized($0)).inserted }
  }

  /// Part numbers match whatever their case.
  static func isSamePart(_ lhs: String, _ rhs: String) -> Bool {
    lhs.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(rhs.trimmingCharacters(in: .whitespaces)) == .orderedSame
  }

  /// Catalogs write set numbers with a variant suffix ("75316-1"); owners usually don't.
  public static func normalized(_ setNumber: String) -> String {
    let trimmed = setNumber.trimmingCharacters(in: .whitespaces).lowercased()
    guard let dashIndex = trimmed.lastIndex(of: "-"),
          trimmed[trimmed.index(after: dashIndex)...].allSatisfy(\.isNumber)
    else { return trimmed }
    return String(trimmed[..<dashIndex])
  }

  /// Whether two set numbers name the same set, "75316" matching "75316-1".
  /// An empty number matches nothing, so a set without one is never taken
  /// for a catalog set.
  public static func isSameSet(_ lhs: String, _ rhs: String) -> Bool {
    let number = normalized(lhs)
    return !number.isEmpty && number == normalized(rhs)
  }

  /// The first candidate whose number names the same set as `setNumber`,
  /// such as the collection's copy of a catalog set.
  public static func firstMatch<Candidate>(
    for setNumber: String,
    in candidates: some Sequence<Candidate>,
    number: (Candidate) -> String
  ) -> Candidate? {
    candidates.first { isSameSet(number($0), setNumber) }
  }
}

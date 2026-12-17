import Foundation

/// Answers "which of my sets could this piece be from?" by combining a
/// catalog lookup with the sets the user owns. Pure logic over the protocols,
/// so it works with any catalog and is tested with a fake.
public nonisolated struct OwnedSetMatcher: Sendable {
  public var catalog: any SetCatalog

  public init(catalog: any SetCatalog) {
    self.catalog = catalog
  }

  /// Owned set numbers that contain the part, in the order the catalog lists them.
  public func ownedSets(containingPart partNumber: String, ownedSetNumbers: Set<String>) async throws -> [CatalogSet] {
    let normalizedOwned = Set(ownedSetNumbers.map(Self.normalized))
    return try await catalog.sets(containingPart: partNumber)
      .filter { normalizedOwned.contains(Self.normalized($0.setNumber)) }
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

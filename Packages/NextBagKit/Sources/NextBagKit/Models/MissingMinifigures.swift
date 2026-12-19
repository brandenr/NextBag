import Foundation

/// The minifigures a set no longer has, by figure number, with how many of
/// each (issue 37). Stored on `LegoSet` as text (`missingMinifiguresRaw`) in
/// `MissingParts`'s format with no color, so the two share their reading,
/// writing and merging, and old builds simply ignore it.
public nonisolated struct MissingMinifigures: Equatable, Sendable {
  private var counts: MissingParts

  public init() {
    counts = MissingParts()
  }

  /// Reads the stored text; lines it can't read are skipped.
  public init(encoded: String) {
    counts = MissingParts(encoded: encoded)
  }

  /// The list from typed entries (issue 38).
  public init(entries: [MissingPartCount]) {
    counts = MissingParts(entries: entries)
  }

  /// The stored text, the same for the same list.
  public var encoded: String { counts.encoded }

  /// One entry for each figure, with no color, for storing typed.
  public var entries: [MissingPartCount] { counts.entries }

  public var isEmpty: Bool { counts.isEmpty }

  /// How many figures are missing in all.
  public var totalFigures: Int { counts.totalPieces }

  public func count(for figureNumber: String) -> Int {
    counts.count(for: Self.key(figureNumber))
  }

  /// Sets how many of a figure are missing; zero or less removes it.
  public mutating func setCount(_ count: Int, for figureNumber: String) {
    counts.setCount(count, for: Self.key(figureNumber))
  }

  /// Both lists together, keeping the larger count where they overlap.
  public func merged(with other: MissingMinifigures) -> MissingMinifigures {
    var result = self
    result.counts = counts.merged(with: other.counts)
    return result
  }

  private static func key(_ figureNumber: String) -> MissingParts.Key {
    MissingParts.Key(partNumber: figureNumber, color: nil)
  }
}

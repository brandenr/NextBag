import Foundation

/// The pieces a set is missing, by part and color, with how many of each.
/// Stored on `LegoSet` as plain text (`missingPartsRaw`), and since schema
/// version 5 also as `missingPartList`. The text syncs through
/// CloudKit with no new record type and old builds simply ignore it.
public nonisolated struct MissingParts: Equatable, Sendable {
  /// One part in one color. An empty color means the catalog gave none.
  public nonisolated struct Key: Hashable, Sendable, Comparable {
    public var partNumber: String
    public var color: String

    public init(partNumber: String, color: String?) {
      self.partNumber = MissingParts.clean(partNumber)
      self.color = MissingParts.clean(color ?? "")
    }

    public static func < (lhs: Key, rhs: Key) -> Bool {
      (lhs.partNumber, lhs.color) < (rhs.partNumber, rhs.color)
    }
  }

  private(set) var counts: [Key: Int] = [:]

  public init() {}

  /// The list from typed entries, as `entries` gives them.
  public init(entries: [MissingPartCount]) {
    for entry in entries where entry.count > 0 {
      let key = Key(partNumber: entry.partNumber, color: entry.color)
      guard !key.partNumber.isEmpty else { continue }
      counts[key, default: 0] += entry.count
    }
  }

  /// One entry for each part and color, sorted like `encoded`, for storing
  /// typed (issue 38).
  public var entries: [MissingPartCount] {
    counts.keys.sorted().map { MissingPartCount(partNumber: $0.partNumber, color: $0.color, count: counts[$0, default: 0]) }
  }

  /// Reads the stored text: one part per line, "part<TAB>color<TAB>count".
  /// Lines it can't read are skipped rather than failing the whole list.
  public init(encoded: String) {
    for line in encoded.split(whereSeparator: \.isNewline) {
      let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
      guard fields.count == 3, let count = Int(fields[2]), count > 0 else { continue }
      let key = Key(partNumber: String(fields[0]), color: String(fields[1]))
      guard !key.partNumber.isEmpty else { continue }
      counts[key, default: 0] += count
    }
  }

  /// The stored text, sorted so the same list always encodes the same way.
  public var encoded: String {
    counts.keys.sorted()
      .map { "\($0.partNumber)\t\($0.color)\t\(counts[$0, default: 0])" }
      .joined(separator: "\n")
  }

  public var isEmpty: Bool { counts.isEmpty }

  /// Both lists together, keeping the larger count where they overlap, so
  /// pieces noted on two copies of a set aren't counted twice.
  public func merged(with other: MissingParts) -> MissingParts {
    var result = self
    for (key, count) in other.counts {
      result.counts[key] = max(result.counts[key, default: 0], count)
    }
    return result
  }

  /// How many pieces are missing in all.
  public var totalPieces: Int { counts.values.reduce(0, +) }

  public func count(for key: Key) -> Int { counts[key, default: 0] }

  /// Sets how many of a part are missing; zero or less removes it.
  public mutating func setCount(_ count: Int, for key: Key) {
    guard !key.partNumber.isEmpty else { return }
    counts[key] = count > 0 ? count : nil
  }

  /// Keeps only parts that are in the set's parts list, capped at the
  /// quantity the set has, for when the list changes.
  public func limited(to quantities: [Key: Int]) -> MissingParts {
    var result = MissingParts()
    for (key, count) in counts {
      result.setCount(min(count, quantities[key, default: 0]), for: key)
    }
    return result
  }

  /// Tabs and line breaks would break the stored text, so they become spaces.
  fileprivate static func clean(_ text: String) -> String {
    text.replacing(/[\t\r\n]+/, with: " ").trimmingCharacters(in: .whitespaces)
  }
}

/// How many of one part, in one color, a set is missing: one stored entry
/// of `MissingParts` (and of `MissingMinifigures`, with no color).
/// Stored with sets since schema version 5: add only optional properties,
/// or builds without them can't read what newer ones saved.
public nonisolated struct MissingPartCount: Codable, Hashable, Sendable {
  public var partNumber: String
  /// Empty when the catalog gave none, or for a minifigure.
  public var color: String
  public var count: Int

  public init(partNumber: String, color: String, count: Int) {
    self.partNumber = partNumber
    self.color = color
    self.count = count
  }
}

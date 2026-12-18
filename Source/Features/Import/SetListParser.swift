import Foundation

/// One set found in a pasted list or an imported file.
nonisolated struct ParsedSet: Hashable, Sendable, Identifiable {
  /// With its variant, as catalogs write it: "75316-1".
  var setNumber: String
  /// The name the list gave, when it gave one.
  var name: String?

  var id: String { setNumber.lowercased() }
}

/// Reads set numbers out of pasted text or a CSV export, such as
/// Rebrickable's set list export. Pure, so it's tested on its own.
///
/// The rules, kept deliberately simple:
/// - A set number is 3 to 7 digits standing on their own, with an optional
///   variant ("75316" or "75316-1"). One without a variant gets "-1".
/// - CSV: when the first line has a comma, semicolon or tab and a column
///   named like "Set Number" or "set_num", only that column is read, and a
///   "Name" column gives each set's name. Other columns, including
///   "Quantity", are ignored: the app keeps one entry per set number.
/// - Anything else is read line by line. A line of only numbers ("75316,
///   10230 42115") gives every number on it. A line with words gives only
///   its first number, and the words beside it become the name ("75316
///   Mandalorian Starfighter", "Mandalorian Starfighter (75316)"), so a
///   year or a piece count later on the line isn't read as a set.
/// - A line that is only a web link is skipped, so a shared wishlist's
///   store links don't add sets.
/// - Numbers repeat at most once, in the order first seen; a later
///   mention can add a name the first one lacked.
/// - A line whose first number is a year, like "Bought 2021", is still read
///   as a set; the preview shows it so it can be removed before importing.
nonisolated enum SetListParser {
  static func parse(_ text: String) -> [ParsedSet] {
    var cleaned = text
    if cleaned.hasPrefix("\u{FEFF}") { cleaned.removeFirst() }
    let lines = cleaned.split(whereSeparator: \.isNewline).map(String.init)
    guard let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return [] }

    var collector = Collector()
    if let header = CSVHeader(lines[first]) {
      for line in lines[(first + 1)...] {
        let cells = splitCSVLine(line, delimiter: header.delimiter)
        guard header.numberColumn < cells.count,
              let number = setNumbers(in: cells[header.numberColumn]).first
        else { continue }
        let name = header.nameColumn.flatMap { $0 < cells.count ? cleanedName(cells[$0]) : nil }
        collector.add(ParsedSet(setNumber: number.normalized, name: name))
      }
    } else {
      for line in lines[first...] {
        for found in parsedLine(line) { collector.add(found) }
      }
    }
    return collector.sets
  }

  /// Writes sets back as plain lines, "75316-1 Mandalorian Starfighter",
  /// which `parse` reads back the same. Used to join lists of different
  /// shapes, since a CSV header only applies to the lines below it.
  static func editableText(_ sets: [ParsedSet]) -> String {
    sets.map { set in
      guard let name = set.name, !name.isEmpty else { return set.setNumber }
      return "\(set.setNumber) \(name)"
    }
    .joined(separator: "\n")
  }

  /// Adds a file's sets to text already in the list. Each is read on its
  /// own and the result written as plain lines, so a CSV file's columns
  /// don't change how the earlier lines read, or the other way round.
  static func combined(_ text: String, with contents: String) -> String {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return contents }
    return editableText(parse(text) + parse(contents))
  }

  /// "75316" becomes "75316-1"; a number with a variant keeps it.
  static func normalizedSetNumber(_ raw: String) -> String? {
    setNumbers(in: raw).first?.normalized
  }

  // MARK: Lines

  private static func parsedLine(_ line: String) -> [ParsedSet] {
    guard !isWebLink(line) else { return [] }
    let found = setNumbers(in: line)
    guard let first = found.first else { return [] }
    guard line.contains(where: \.isLetter) else {
      return found.map { ParsedSet(setNumber: $0.normalized) }
    }
    let before = cleanedName(String(line[..<first.range.lowerBound]))
    let after = cleanedName(String(line[first.range.upperBound...]))
    let name: String?
    if let after, after.contains(where: \.isLetter) {
      name = after
    } else if let before, before.contains(where: \.isLetter) {
      name = before
    } else {
      name = nil
    }
    return [ParsedSet(setNumber: first.normalized, name: name)]
  }

  /// A line that is only a web link, such as a store link in a shared
  /// wishlist. Its digits belong to the link, not to a set.
  private static func isWebLink(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces).lowercased()
    return (trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://")) && !trimmed.contains(" ")
  }

  /// Trims spaces, bullets, brackets and separators from around a name.
  /// Nil when nothing is left.
  private static func cleanedName(_ raw: String) -> String? {
    let separators = CharacterSet.whitespacesAndNewlines
      .union(CharacterSet(charactersIn: "-–—:;,.|()[]{}#*•\"'"))
    let trimmed = raw.trimmingCharacters(in: separators)
    return trimmed.isEmpty ? nil : trimmed
  }

  // MARK: Set numbers

  nonisolated struct FoundNumber {
    var base: Substring
    var variant: Substring?
    var range: Range<String.Index>

    var normalized: String { "\(base)-\(variant ?? "1")" }
  }

  /// Every set number in the text, in order. Word boundaries are the plain
  /// ASCII kind, so "75316,10230" gives two numbers.
  static func setNumbers(in text: String) -> [FoundNumber] {
    let pattern = /\b(\d{3,7})(?:-(\d+))?\b/.wordBoundaryKind(.simple).asciiOnlyDigits()
    return text.matches(of: pattern).map { match in
      FoundNumber(base: match.output.1, variant: match.output.2, range: match.range)
    }
  }

  // MARK: CSV

  private nonisolated struct CSVHeader {
    var delimiter: Character
    var numberColumn: Int
    var nameColumn: Int?

    private static let numberNames: Set<String> = ["set number", "set num", "setnumber", "set no", "set #", "set", "number"]
    private static let nameNames: Set<String> = ["name", "set name", "title"]

    init?(_ line: String) {
      let delimiters: [Character] = [",", ";", "\t"]
      guard let delimiter = delimiters.first(where: { line.contains($0) }) else { return nil }
      let cells = SetListParser.splitCSVLine(line, delimiter: delimiter).map {
        $0.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "_", with: " ")
      }
      guard let numberColumn = cells.firstIndex(where: Self.numberNames.contains) else { return nil }
      self.delimiter = delimiter
      self.numberColumn = numberColumn
      self.nameColumn = cells.firstIndex(where: Self.nameNames.contains)
    }
  }

  /// Splits one CSV line, honoring quoted cells ("Star Wars, UCS") and
  /// doubled quotes inside them.
  static func splitCSVLine(_ line: String, delimiter: Character) -> [String] {
    var cells: [String] = []
    var current = ""
    var inQuotes = false
    var index = line.startIndex
    while index < line.endIndex {
      let character = line[index]
      if inQuotes {
        if character == "\"" {
          let next = line.index(after: index)
          if next < line.endIndex, line[next] == "\"" {
            current.append("\"")
            index = next
          } else {
            inQuotes = false
          }
        } else {
          current.append(character)
        }
      } else if character == "\"" {
        inQuotes = true
      } else if character == delimiter {
        cells.append(current)
        current = ""
      } else {
        current.append(character)
      }
      index = line.index(after: index)
    }
    cells.append(current)
    return cells
  }

  // MARK: Collecting

  private nonisolated struct Collector {
    var sets: [ParsedSet] = []
    private var positions: [String: Int] = [:]

    mutating func add(_ set: ParsedSet) {
      if let position = positions[set.id] {
        if sets[position].name == nil { sets[position].name = set.name }
        return
      }
      positions[set.id] = sets.count
      sets.append(set)
    }
  }
}

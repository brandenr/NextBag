import Foundation
import Observation
import OSLog
import SwiftData

/// Adds the new sets from a parsed list to the collection: looks each one up
/// in the catalog when it can (one at a time, paced for Rebrickable), keeps a
/// set with just its number when the lookup fails, and saves once.
@MainActor
@Observable
final class SetListImporter {
  struct Summary: Equatable, Sendable {
    var added = 0
    /// Already in the collection, so skipped.
    var skipped = 0
    /// Added with only their number because the catalog had no details.
    var withoutDetails = 0
  }

  enum Phase: Equatable {
    case idle
    case running(done: Int, total: Int)
    case finished(Summary)
    case failed(String)
  }

  private(set) var phase = Phase.idle
  /// Pause between catalog lookups; Rebrickable allows about one a second.
  private let pace: Duration
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")

  init(pace: Duration = .seconds(1)) {
    self.pace = pace
  }

  var isRunning: Bool {
    if case .running = phase { return true }
    return false
  }

  /// The sets in `parsed` that aren't in the collection yet, by
  /// `OwnedSetMatcher.normalized` number. Two variants of one number
  /// ("6038-1", "6038-2") would be saved as the same number, so only the
  /// first is new.
  nonisolated static func newSets(_ parsed: [ParsedSet], existingNumbers: [String]) -> [ParsedSet] {
    var seen = Set(existingNumbers.map(OwnedSetMatcher.normalized))
    return parsed.filter { seen.insert(OwnedSetMatcher.normalized($0.setNumber)).inserted }
  }

  /// Imports the sets that are new. With a catalog, fills in each set's
  /// name, theme and pieces; without one, or when a lookup fails, the set
  /// keeps the list's name or "Set" and its number. Returns once saved, or
  /// without changing anything when cancelled.
  func importSets(
    _ parsed: [ParsedSet],
    kind: SetKind,
    catalog: (any SetCatalog)?,
    into context: ModelContext
  ) async {
    guard !isRunning else { return }
    let existing: [LegoSet]
    do {
      existing = try context.fetch(FetchDescriptor<LegoSet>())
    } catch {
      Self.logger.error("Reading sets before an import failed: \(error.localizedDescription, privacy: .public)")
      phase = .failed("Your sets couldn't be read, so nothing was imported. Try again.")
      return
    }
    let fresh = Self.newSets(parsed, existingNumbers: existing.map(\.setNumber))
    let themes = SetDetailsDraft.themeChoices(from: existing.map(\.theme))
    var summary = Summary(skipped: parsed.count - fresh.count)
    phase = .running(done: 0, total: fresh.count)

    var drafts: [SetDetailsDraft] = []
    var lookups = catalog
    for (index, item) in fresh.enumerated() {
      guard !Task.isCancelled else { return stopEarly() }
      var found: CatalogSet?
      if let catalog = lookups {
        if index > 0, pace > .zero {
          do { try await Task.sleep(for: pace) } catch { return stopEarly() }
        }
        do {
          found = try await catalog.set(number: item.setNumber)
        } catch {
          switch CatalogPictureBackfill.stopReason(for: error) {
          case .cancelled:
            return stopEarly()
          case .needsKey, .offline, .busy:
            // Every later lookup would fail the same way: keep the numbers.
            lookups = nil
          case nil:
            break
          }
        }
      }
      if let found {
        drafts.append(SetDetailsDraft(found, existingThemes: themes, kind: kind).cleaned)
      } else {
        summary.withoutDetails += 1
        drafts.append(Self.draft(for: item, kind: kind))
      }
      phase = .running(done: index + 1, total: fresh.count)
    }

    guard !Task.isCancelled else { return stopEarly() }
    // Sets may have arrived during the lookups, from another window or
    // through iCloud: check again so none is added twice.
    if let current = try? context.fetch(FetchDescriptor<LegoSet>()) {
      let owned = Set(current.map { OwnedSetMatcher.normalized($0.setNumber) })
      let before = drafts.count
      drafts.removeAll { owned.contains(OwnedSetMatcher.normalized($0.setNumber)) }
      summary.skipped += before - drafts.count
    }
    let now = Date.now
    var inserted: [LegoSet] = []
    for (index, draft) in drafts.enumerated() {
      let set = LegoSet(
        setNumber: draft.setNumber,
        name: draft.name,
        theme: draft.theme,
        pieceCount: draft.pieceCount,
        kind: draft.kind,
        // A millisecond apart, so "newest first" keeps the list's order stable.
        dateAdded: now.addingTimeInterval(Double(index) / 1000)
      )
      context.insert(set)
      inserted.append(set)
    }
    do {
      try context.save()
      summary.added = drafts.count
      phase = .finished(summary)
    } catch {
      // Take back only the sets this import added; a rollback would also
      // throw away unsaved edits made elsewhere in the app.
      for set in inserted { context.delete(set) }
      Self.logger.error("Saving imported sets failed: \(error.localizedDescription, privacy: .public)")
      phase = .failed("The sets couldn't be saved, so nothing was imported. Try again.")
    }
  }

  /// A cancelled import adds nothing.
  private func stopEarly() {
    phase = .idle
  }

  /// A set with only what the list gave: its name, or "Set" and its number.
  nonisolated static func draft(for item: ParsedSet, kind: SetKind) -> SetDetailsDraft {
    let name = item.name ?? SetDetailsDraft.placeholderName(forSetNumber: item.setNumber)
    return SetDetailsDraft(name: name, setNumber: item.setNumber, kind: kind).cleaned
  }

  /// One line on how the import went.
  nonisolated static func message(for summary: Summary) -> String {
    var parts: [String] = []
    parts.append(summary.added == 1 ? "Added 1 set." : "Added \(summary.added) sets.")
    if summary.skipped > 0 {
      parts.append(summary.skipped == 1 ? "1 was already in your sets." : "\(summary.skipped) were already in your sets.")
    }
    if summary.withoutDetails > 0 {
      parts.append(summary.withoutDetails == 1
        ? "1 has only its number; edit it to fill in the rest."
        : "\(summary.withoutDetails) have only their number; edit them to fill in the rest.")
    }
    return parts.joined(separator: " ")
  }
}

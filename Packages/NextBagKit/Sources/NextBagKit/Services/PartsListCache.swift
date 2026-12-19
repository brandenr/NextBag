import Foundation
import os

/// Sets' parts lists kept on the device, so each list is fetched once a
/// month rather than every time it's shown, spilled or searched for a
/// piece. A set the catalog has no list for (or an empty one) is remembered
/// for a day, so it isn't asked about on every search but a list added
/// later still shows up. Lists live in memory and as one small
/// file per set in the caches folder, which the system may clear; anything
/// unreadable counts as not saved.
actor PartsListCache {
  /// The app's one cache, in its caches folder.
  nonisolated static let shared = PartsListCache(
    directory: URL.cachesDirectory.appending(path: "PartsLists", directoryHint: .isDirectory)
  )

  /// What's saved for one set: its parts, or nil when the catalog has no list.
  nonisolated struct Entry: Codable, Sendable {
    var savedAt: Date
    var parts: [CatalogPart]?
  }

  /// A saved list, or that the catalog has none.
  nonisolated enum Lookup: Equatable, Sendable {
    case parts([CatalogPart])
    case noList
  }

  private let directory: URL
  /// How long a saved list is trusted. A set's parts rarely change.
  private let maximumAge: TimeInterval
  /// How long "no list" or an empty list is trusted.
  private let emptyAge: TimeInterval = 24 * 60 * 60
  private let now: @Sendable () -> Date
  private var memory: [String: Entry] = [:]
  private let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "PartsListCache")

  init(directory: URL, maximumAge: TimeInterval = 30 * 24 * 60 * 60, now: @escaping @Sendable () -> Date = { Date() }) {
    self.directory = directory
    self.maximumAge = maximumAge
    self.now = now
  }

  /// The saved answer for a set, when there is one younger than `maximumAge`.
  func lookup(setNumber: String) -> Lookup? {
    guard let key = Self.key(for: setNumber) else { return nil }
    guard let entry = memory[key] ?? readEntry(key) else { return nil }
    let age = entry.parts?.isEmpty == false ? maximumAge : min(emptyAge, maximumAge)
    guard now().timeIntervalSince(entry.savedAt) < age else {
      memory[key] = nil
      return nil
    }
    memory[key] = entry
    return entry.parts.map(Lookup.parts) ?? .noList
  }

  /// Saves a set's parts, or nil when the catalog has no list for it.
  func save(_ parts: [CatalogPart]?, setNumber: String) {
    guard let key = Self.key(for: setNumber) else { return }
    let entry = Entry(savedAt: now(), parts: parts)
    memory[key] = entry
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try JSONEncoder().encode(entry).write(to: fileURL(key), options: .atomic)
    } catch {
      logger.error("Couldn't save the parts list for \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Forgets every saved list.
  func removeAll() {
    memory = [:]
    do {
      if FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: directory)
      }
    } catch {
      logger.error("Couldn't clear saved parts lists: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// One name per catalog set: "75316" and "75316-1" share it, "75316-2"
  /// doesn't. Nil for a number no catalog set has (empty, spaces, slashes).
  nonisolated static func key(for setNumber: String) -> String? {
    guard let number = SetDetailsDraft.catalogSetNumber(setNumber) else { return nil }
    let safe = number.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }
    return safe.isEmpty ? nil : safe
  }

  private func fileURL(_ key: String) -> URL {
    directory.appending(path: "\(key).json", directoryHint: .notDirectory)
  }

  private func readEntry(_ key: String) -> Entry? {
    let url = fileURL(key)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
    do {
      return try JSONDecoder().decode(Entry.self, from: Data(contentsOf: url))
    } catch {
      logger.error("Couldn't read the saved parts list for \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }
}

/// A catalog whose parts lists come from a `PartsListCache` when it has
/// them, so the parts list screen, the brick spill and the piece finder share
/// one fetch per set. Lists it does fetch are spaced at least
/// `fetchInterval` apart, since the piece finder may ask for every owned set
/// in a row and the catalog is rate-limited. Everything else goes straight
/// to `base`.
actor CachedPartsCatalog: SetCatalog {
  nonisolated let base: any SetCatalog
  private let cache: PartsListCache
  private let fetchInterval: Duration
  private let clock = ContinuousClock()
  /// When the next fetch may start.
  private var nextFetch: ContinuousClock.Instant?

  init(base: any SetCatalog, cache: PartsListCache, fetchInterval: Duration = .seconds(1)) {
    self.base = base
    self.cache = cache
    self.fetchInterval = fetchInterval
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    // No catalog set has a number like this (spaces, slashes), so don't ask.
    guard PartsListCache.key(for: setNumber) != nil else { throw ServiceError.notFound }
    switch await cache.lookup(setNumber: setNumber) {
    case .parts(let parts)?: return parts
    case .noList?: throw ServiceError.notFound
    case nil: break
    }
    try await waitForTurn()
    do {
      let parts = try await base.parts(inSet: setNumber)
      await cache.save(parts, setNumber: setNumber)
      return parts
    } catch ServiceError.notFound {
      await cache.save(nil, setNumber: setNumber)
      throw ServiceError.notFound
    }
  }

  func set(number: String) async throws -> CatalogSet {
    try await base.set(number: number)
  }

  func minifigures(inSet setNumber: String) async throws -> [CatalogMinifigure] {
    try await base.minifigures(inSet: setNumber)
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    try await base.sets(containingPart: partNumber)
  }

  func catalogPartNumber(for partNumber: String) async throws -> String {
    try await base.catalogPartNumber(for: partNumber)
  }

  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage {
    try await base.searchSets(query)
  }

  func themes() async throws -> [CatalogTheme] {
    try await base.themes()
  }

  /// Takes the next fetch slot and waits for it. Slots are handed out before
  /// the wait, so callers that arrive together still go one apart.
  private func waitForTurn() async throws {
    let now = clock.now
    let slot = max(now, nextFetch ?? now)
    nextFetch = slot.advanced(by: fetchInterval)
    if slot > now {
      try await clock.sleep(until: slot)
    }
  }
}

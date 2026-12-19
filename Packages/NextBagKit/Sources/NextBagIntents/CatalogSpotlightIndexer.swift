import AppIntents
import CoreSpotlight
import Foundation
import NextBagKit
import Observation
import OSLog
import SwiftData

/// Puts every LEGO set in Spotlight when "Show all LEGO sets in Spotlight"
/// is on (issue 46), so a set's name or number finds it whether it's owned
/// or not; tapping one opens its catalog page (`OpenCatalogSetIntent`).
/// Owned sets stay with `SetSpotlightIndexer` and are left out here, so each
/// shows once. Checks Rebrickable's downloadable set list at most once a
/// week, parses it only when it changed, and reindexes only what changed.
/// Text only, with no pictures, to keep Spotlight's copy small.
@MainActor
@Observable
public final class CatalogSpotlightIndexer {
  public enum Status: Equatable, Sendable {
    /// The setting is off.
    case off
    case working
    /// How many catalog sets Spotlight holds, and when the list was checked.
    case ready(count: Int, checkedAt: Date)
    /// The last update failed; Spotlight keeps what it had.
    case failed
  }

  public private(set) var status = Status.off

  private let container: ModelContainer
  private let download: CatalogSetDownload
  private let store: CatalogSpotlightStore
  private let writer: any CatalogSpotlightWriter
  private let defaults: UserDefaults
  private let now: () -> Date
  /// What Spotlight holds, loaded from `store` once.
  @ObservationIgnored private var list: CatalogSpotlightList?
  @ObservationIgnored private var hasLoaded = false
  /// The latest update; each new one waits for it, so they never overlap.
  @ObservationIgnored private var lastWork: Task<Void, Never>?
  @ObservationIgnored private let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Spotlight")

  public init(
    container: ModelContainer,
    http: any HTTPClient = AppServices.liveHTTP,
    store: CatalogSpotlightStore = .live,
    writer: any CatalogSpotlightWriter = LiveCatalogSpotlightWriter(),
    defaults: UserDefaults = .standard,
    now: @escaping () -> Date = { Date() }
  ) {
    self.container = container
    download = CatalogSetDownload(http: http)
    self.store = store
    self.writer = writer
    self.defaults = defaults
    self.now = now
  }

  public var isEnabled: Bool { defaults.bool(forKey: SettingsKey.catalogSpotlightEnabled) }

  /// At launch: brings the catalog up to date if it's on and a week has passed.
  public func start() {
    guard isEnabled else { return }
    status = .working
    enqueue { await $0.update(force: false) }
  }

  /// Turns the catalog on (indexing it now) or off (clearing it from Spotlight).
  public func setEnabled(_ enabled: Bool) {
    defaults.set(enabled, forKey: SettingsKey.catalogSpotlightEnabled)
    status = enabled ? .working : .off
    enqueue { indexer in
      if enabled {
        await indexer.update(force: true)
      } else {
        await indexer.clear()
      }
    }
  }

  /// The collection changed: a set just added leaves the catalog's part of
  /// Spotlight, and a set just removed comes back to it.
  public func ownedSetsChanged() {
    guard isEnabled else { return }
    enqueue { await $0.update(force: false, download: false) }
  }

  /// Waits for the work queued so far. For tests.
  func finishWork() async {
    await lastWork?.value
  }

  // MARK: Work

  private func enqueue(_ work: @escaping @MainActor @Sendable (CatalogSpotlightIndexer) async -> Void) {
    let previous = lastWork
    lastWork = Task { [weak self] in
      await previous?.value
      guard let self else { return }
      await work(self)
    }
  }

  private func loadList() async -> CatalogSpotlightList? {
    if !hasLoaded {
      list = await store.load()
      hasLoaded = true
    }
    return list
  }

  /// Downloads the list when `force` or a week has passed (and `download`
  /// allows), then applies what changed, owned sets left out.
  private func update(force: Bool, download allowsDownload: Bool = true) async {
    guard isEnabled else { return }
    let previous = await loadList()
    let date = now()
    var sets = previous?.sets ?? []
    var version = previous?.version ?? ""
    var checkedAt = previous?.checkedAt ?? .distantPast

    if allowsDownload, force || previous?.isDue(now: date) ?? true {
      do {
        switch try await download.fetch(ifChangedFrom: previous?.version) {
        case .unchanged: break
        case .updated(let newSets, let newVersion):
          sets = newSets
          version = newVersion
        }
        checkedAt = date
      } catch {
        logger.error("The catalog list couldn't be downloaded: \(error.localizedDescription, privacy: .public)")
        status = previous.map { Status.ready(count: $0.indexedNumbers.count, checkedAt: $0.checkedAt) } ?? .failed
        if previous == nil { return }
      }
    }
    // Turned off while downloading.
    guard isEnabled else { return }

    let base = previous ?? CatalogSpotlightList(version: "", checkedAt: .distantPast, sets: [], indexedNumbers: [])
    let changes = base.changes(to: sets, owned: ownedSetNumbers())
    do {
      // With nothing on record, clear what an earlier install may have left.
      if previous == nil { try await writer.removeAll() }
      if !changes.toRemove.isEmpty { try await writer.remove(changes.toRemove) }
      if !changes.toIndex.isEmpty { try await writer.index(changes.toIndex) }
      let updated = base.applying(changes, sets: sets, version: version, checkedAt: checkedAt)
      if updated != previous {
        list = updated
        await store.save(updated)
      }
      status = .ready(count: updated.indexedNumbers.count, checkedAt: updated.checkedAt)
    } catch {
      logger.error("Spotlight didn't take the catalog: \(error.localizedDescription, privacy: .public)")
      status = .failed
    }
  }

  private func clear() async {
    do {
      try await writer.removeAll()
    } catch {
      logger.error("The catalog couldn't be cleared from Spotlight: \(error.localizedDescription, privacy: .public)")
    }
    list = nil
    hasLoaded = true
    await store.remove()
    if !isEnabled { status = .off }
  }

  private func ownedSetNumbers() -> Set<String> {
    do {
      return Set(try container.mainContext.fetch(FetchDescriptor<LegoSet>()).map(\.setNumber))
    } catch {
      logger.error("The collection couldn't be read for Spotlight: \(error.localizedDescription, privacy: .public)")
      return []
    }
  }
}

/// Where `CatalogSpotlightIndexer` keeps its `CatalogSpotlightList`, read
/// and written off the main actor (it holds the whole catalog). Unreadable
/// counts as none, which reindexes from scratch.
public nonisolated struct CatalogSpotlightStore: Sendable {
  public static let live = CatalogSpotlightStore(
    file: URL.applicationSupportDirectory.appending(path: "CatalogSpotlight.json", directoryHint: .notDirectory)
  )

  let file: URL

  public init(file: URL) {
    self.file = file
  }

  @concurrent
  func load() async -> CatalogSpotlightList? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    do {
      return try JSONDecoder().decode(CatalogSpotlightList.self, from: Data(contentsOf: file))
    } catch {
      Self.logger.error("The saved catalog list couldn't be read: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  @concurrent
  func save(_ list: CatalogSpotlightList) async {
    do {
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(list).write(to: file, options: .atomic)
    } catch {
      Self.logger.error("The catalog list couldn't be saved: \(error.localizedDescription, privacy: .public)")
    }
  }

  @concurrent
  func remove() async {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: file)
    } catch {
      Self.logger.error("The catalog list couldn't be removed: \(error.localizedDescription, privacy: .public)")
    }
  }

  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Spotlight")
}

/// Writes catalog sets to Spotlight. A protocol so tests can watch the writes.
public nonisolated protocol CatalogSpotlightWriter: Sendable {
  func index(_ sets: [CatalogSet]) async throws
  func remove(_ setNumbers: [String]) async throws
  func removeAll() async throws
}

/// Writes catalog sets to the device's Spotlight index as `CatalogSetEntity`
/// items, in batches so a first run of tens of thousands stays manageable.
public nonisolated struct LiveCatalogSpotlightWriter: CatalogSpotlightWriter {
  private let batchSize = 1_000

  public init() {}

  @concurrent
  public func index(_ sets: [CatalogSet]) async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    let index = CSSearchableIndex.default()
    for start in stride(from: 0, to: sets.count, by: batchSize) {
      try Task.checkCancellation()
      let batch = sets[start..<min(start + batchSize, sets.count)].map { CatalogSetEntity($0) }
      try await index.indexAppEntities(batch)
    }
  }

  @concurrent
  public func remove(_ setNumbers: [String]) async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    try await CSSearchableIndex.default().deleteAppEntities(identifiedBy: setNumbers, ofType: CatalogSetEntity.self)
  }

  @concurrent
  public func removeAll() async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    try await CSSearchableIndex.default().deleteAppEntities(ofType: CatalogSetEntity.self)
  }
}

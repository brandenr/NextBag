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
  /// The owned set numbers the index last left out, so a change to a set
  /// that leaves the collection as it was costs nothing.
  @ObservationIgnored private var lastOwned: Set<String>?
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

  /// At launch and each time the app comes back: brings the catalog up to
  /// date if it's on and a week has passed. Off, it clears catalog items an
  /// earlier session left behind (one that quit before clearing them).
  public func start() {
    if isEnabled {
      enqueue { await $0.update(force: false) }
    } else if store.exists {
      enqueue { await $0.clear() }
    }
  }

  /// Turns the catalog on (indexing it now) or off (clearing it from
  /// Spotlight, stopping an update under way).
  public func setEnabled(_ enabled: Bool) {
    defaults.set(enabled, forKey: SettingsKey.catalogSpotlightEnabled)
    status = enabled ? .working : .off
    if !enabled { lastWork?.cancel() }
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
  /// allows), then applies what changed, owned sets left out. Without a
  /// saved list, nothing happens until a download succeeds.
  private func update(force: Bool, download allowsDownload: Bool = true) async {
    guard isEnabled else { return }
    let previous = await loadList()
    if let previous, status == .off {
      status = .ready(count: previous.indexedNumbers.count, checkedAt: previous.checkedAt)
    }
    let date = now()
    var sets = previous?.sets ?? []
    var version = previous?.version ?? ""
    var checkedAt = previous?.checkedAt ?? .distantPast
    var isNewList = false

    if allowsDownload, force || previous?.isDue(now: date) ?? true {
      status = .working
      do {
        switch try await download.fetch(ifChangedFrom: previous?.version) {
        case .unchanged: break
        case .updated(let newSets, let newVersion):
          sets = newSets
          version = newVersion
          isNewList = true
        }
        checkedAt = date
      } catch {
        logger.error("The catalog list couldn't be downloaded: \(error.localizedDescription, privacy: .public)")
        status = previous.map { Status.ready(count: $0.indexedNumbers.count, checkedAt: $0.checkedAt) } ?? .failed
      }
    }
    // Turned off while downloading, or nothing to index yet.
    guard isEnabled, previous != nil || isNewList else { return }

    let owned = ownedSetNumbers()
    if !isNewList, checkedAt == previous?.checkedAt, owned == lastOwned { return }
    let base = previous ?? CatalogSpotlightList(version: "", checkedAt: .distantPast, sets: [], indexedNumbers: [])
    // A new list indexes every set again, which also restores any the
    // system dropped from Spotlight since.
    let plan = await Self.plan(from: base, to: sets, owned: owned, reindexingAll: isNewList, version: version, checkedAt: checkedAt)
    do {
      // With nothing on record, clear what an earlier install may have left.
      if previous == nil { try await writer.removeAll() }
      if !plan.changes.toRemove.isEmpty { try await writer.remove(plan.changes.toRemove) }
      if !plan.changes.toIndex.isEmpty { try await writer.index(plan.changes.toIndex) }
      lastOwned = owned
      if plan.updated != previous {
        list = plan.updated
        await store.save(plan.updated)
      }
      status = .ready(count: plan.updated.indexedNumbers.count, checkedAt: plan.updated.checkedAt)
    } catch is CancellationError {
      return
    } catch {
      logger.error("Spotlight didn't take the catalog: \(error.localizedDescription, privacy: .public)")
      status = .failed
    }
  }

  /// Works out the changes and the list after them off the main actor: the
  /// catalog has tens of thousands of sets.
  @concurrent
  private nonisolated static func plan(
    from base: CatalogSpotlightList,
    to sets: [CatalogSet],
    owned: Set<String>,
    reindexingAll: Bool,
    version: String,
    checkedAt: Date
  ) async -> (changes: CatalogSpotlightList.Changes, updated: CatalogSpotlightList) {
    let changes = base.changes(to: sets, owned: owned, reindexingAll: reindexingAll)
    return (changes, base.applying(changes, sets: sets, version: version, checkedAt: checkedAt))
  }

  private func clear() async {
    do {
      try await writer.removeAll()
    } catch {
      // The saved list stays, so the next launch tries again.
      logger.error("The catalog couldn't be cleared from Spotlight: \(error.localizedDescription, privacy: .public)")
      return
    }
    list = nil
    hasLoaded = true
    lastOwned = nil
    await store.remove()
    if !isEnabled { status = .off }
  }

  private func ownedSetNumbers() -> Set<String> {
    do {
      return Set(try SetEntityQuery.allSets(in: container.mainContext).map(\.setNumber))
    } catch {
      return []
    }
  }
}

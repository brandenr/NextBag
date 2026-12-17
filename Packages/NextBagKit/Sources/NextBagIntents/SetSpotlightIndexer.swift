import AppIntents
import CoreData
import CoreSpotlight
import Foundation
import NextBagKit
import OSLog
import SwiftData

/// Keeps Spotlight's copy of the sets current, so searching for a set's
/// name, number or theme finds it and a tap opens it (`OpenSetIntent`).
/// Indexes everything once per launch (clearing what an earlier launch left,
/// such as sets deleted since), then only the sets that change, a moment
/// after each save here or each download from iCloud.
@MainActor
public final class SetSpotlightIndexer {
  /// Cover thumbnails' longest side, in pixels.
  nonisolated static let thumbnailEdge = 300

  private let container: ModelContainer
  private let afterIndexing: () -> Void
  private let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Spotlight")

  /// What Spotlight holds now, by set ID.
  private var indexed: [String: Entry] = [:]
  /// Cover thumbnails by set ID, kept while the cover stays the same.
  private var thumbnails: [String: Thumbnail] = [:]
  private var hasIndexedOnce = false
  private var isRefreshing = false
  private var needsAnotherPass = false
  private var pending: Task<Void, Never>?
  private var watchers: [Task<Void, Never>] = []

  /// What an indexed set showed, to tell whether it changed.
  private nonisolated struct Entry: Equatable, Sendable {
    var fields: [String]
    var coverKey: String
  }

  private nonisolated struct Thumbnail: Sendable {
    var coverKey: String
    var jpeg: Data?
  }

  /// A cover photo to shrink away from the main actor.
  private nonisolated struct Cover: Sendable {
    var setID: String
    var coverKey: String
    var data: Data
  }

  /// - Parameter afterIndexing: Runs after Spotlight takes a change, so
  ///   the app can tell Siri about the new set names.
  public init(container: ModelContainer, afterIndexing: @escaping () -> Void = {}) {
    self.container = container
    self.afterIndexing = afterIndexing
  }

  isolated deinit {
    pending?.cancel()
    for watcher in watchers { watcher.cancel() }
  }

  /// Indexes the sets now and listens for changes. Calling it again does nothing.
  public func start() {
    guard watchers.isEmpty, CSSearchableIndex.isIndexingAvailable() else { return }
    // Made here, not in the tasks, so they buffer anything posted before
    // the tasks first run.
    let saves = NotificationCenter.default.notifications(named: ModelContext.didSave)
    let syncEvents = NotificationCenter.default.notifications(named: NSPersistentCloudKitContainer.eventChangedNotification)
    watchers.append(Task { @MainActor [weak self] in
      for await _ in saves {
        guard let self else { return }
        scheduleRefresh()
      }
    })
    watchers.append(Task { @MainActor [weak self] in
      for await note in syncEvents {
        guard let self else { return }
        // Only a finished download can bring new or changed sets.
        guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
          as? NSPersistentCloudKitContainer.Event,
          event.type == .import, event.endDate != nil
        else { continue }
        scheduleRefresh()
      }
    })
    scheduleRefresh(after: .zero)
  }

  /// Refreshes the index after `delay`; a newer call restarts the wait, so
  /// a burst of saves is indexed once.
  public func scheduleRefresh(after delay: Duration = .seconds(1)) {
    pending?.cancel()
    pending = Task { [weak self] in
      if delay > .zero {
        do { try await Task.sleep(for: delay) } catch { return }
      }
      await self?.refresh()
    }
  }

  /// Brings Spotlight in step with the store. A call while one is running
  /// makes that one go round again when it ends.
  func refresh() async {
    guard !isRefreshing else {
      needsAnotherPass = true
      return
    }
    isRefreshing = true
    repeat {
      needsAnotherPass = false
      await refreshOnce()
    } while needsAnotherPass
    isRefreshing = false
  }

  private func refreshOnce() async {
    let sets: [LegoSet]
    do {
      sets = try SetEntityQuery.allSets(in: container.mainContext)
    } catch {
      return
    }

    var bases: [(entity: SetEntity, coverKey: String)] = []
    var toShrink: [Cover] = []
    for set in sets {
      guard let entity = SetEntity(set) else { continue }
      let cover = set.coverPhoto
      let coverKey = cover.flatMap { SetEntityID.string(for: $0.persistentModelID) } ?? ""
      if thumbnails[entity.id]?.coverKey != coverKey {
        if let cover, !coverKey.isEmpty {
          toShrink.append(Cover(setID: entity.id, coverKey: coverKey, data: cover.imageData))
        } else {
          thumbnails[entity.id] = Thumbnail(coverKey: coverKey, jpeg: nil)
        }
      }
      bases.append((entity, coverKey))
    }
    for shrunk in await Self.shrink(toShrink) {
      thumbnails[shrunk.setID] = Thumbnail(coverKey: shrunk.coverKey, jpeg: shrunk.data.isEmpty ? nil : shrunk.data)
    }

    var entities: [SetEntity] = []
    var entries: [String: Entry] = [:]
    for (base, coverKey) in bases {
      var entity = base
      if let thumbnail = thumbnails[entity.id], thumbnail.coverKey == coverKey {
        entity.thumbnail = thumbnail.jpeg
      }
      entities.append(entity)
      entries[entity.id] = Entry(fields: [entity.name, entity.setNumber, entity.theme, entity.status], coverKey: coverKey)
    }
    thumbnails = thumbnails.filter { entries[$0.key] != nil }

    let changed = hasIndexedOnce ? entities.filter { indexed[$0.id] != entries[$0.id] } : entities
    let removed = indexed.keys.filter { entries[$0] == nil }
    guard !hasIndexedOnce || !changed.isEmpty || !removed.isEmpty else { return }
    do {
      try await Self.write(changed, removing: removed, replacingAll: !hasIndexedOnce)
      indexed = entries
      hasIndexedOnce = true
      afterIndexing()
    } catch {
      logger.error("Spotlight didn't take the sets: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Shrinks covers to thumbnails off the main actor. A cover that can't be
  /// read comes back with no data.
  @concurrent
  private nonisolated static func shrink(_ covers: [Cover]) async -> [Cover] {
    covers.map { cover in
      var shrunk = cover
      shrunk.data = ImageDownscaler.jpeg(from: cover.data, maxEdge: thumbnailEdge) ?? Data()
      return shrunk
    }
  }

  @concurrent
  private nonisolated static func write(_ entities: [SetEntity], removing removed: [String], replacingAll: Bool) async throws {
    let index = CSSearchableIndex.default()
    if replacingAll {
      try await index.deleteAppEntities(ofType: SetEntity.self)
    } else if !removed.isEmpty {
      try await index.deleteAppEntities(identifiedBy: removed, ofType: SetEntity.self)
    }
    if !entities.isEmpty {
      try await index.indexAppEntities(entities)
    }
  }
}

import CoreData
import Foundation
import Observation

/// What iCloud sync is doing, worked out from the sync events the store
/// posts. Pure, so it's tested without a store.
struct SyncActivity: Equatable, Sendable {
  enum State: Equatable, Sendable {
    /// The store opened without iCloud (no iCloud entitlement, or the
    /// synced store failed to open), so nothing leaves this device.
    case off
    /// Syncing is set up but nothing has happened yet.
    case waiting
    case syncing
    case upToDate
    /// The last sync didn't finish, for example because iCloud is signed
    /// out or full. The store keeps working; sync tries again later.
    case failed
  }

  let isEnabled: Bool
  private(set) var running: Set<UUID> = []
  private(set) var hasImported = false
  private(set) var lastFailed = false

  /// - Parameter hasImported: A download from iCloud finished on an
  ///   earlier launch, so an empty collection really is empty.
  init(isEnabled: Bool, hasImported: Bool = false) {
    self.isEnabled = isEnabled
    self.hasImported = hasImported
  }

  /// Records an event starting (`finished` false) or ending.
  mutating func record(id: UUID, isImport: Bool, finished: Bool, succeeded: Bool) {
    guard isEnabled else { return }
    if finished {
      running.remove(id)
      lastFailed = !succeeded
      if succeeded, isImport { hasImported = true }
    } else {
      running.insert(id)
    }
  }

  var state: State {
    guard isEnabled else { return .off }
    if !running.isEmpty { return .syncing }
    if lastFailed { return .failed }
    return hasImported ? .upToDate : .waiting
  }

  /// True while the first download from iCloud is under way, when an empty
  /// store may only mean the sets haven't arrived yet.
  var isFirstSyncRunning: Bool { isEnabled && !hasImported && !running.isEmpty }

  /// A short line for the collection header and Settings, or nil when
  /// there's nothing worth saying.
  var summary: String? {
    switch state {
    case .off: "Not syncing with iCloud"
    case .syncing: "Syncing with iCloud…"
    case .failed: "iCloud sync didn't finish. It will try again."
    case .waiting, .upToDate: nil
    }
  }
}

/// Watches the store's iCloud sync events. One per app, in the environment.
@MainActor
@Observable
final class SyncMonitor {
  private(set) var activity: SyncActivity
  @ObservationIgnored private var observer: (any NSObjectProtocol)?

  /// - Parameter isEnabled: Whether the store opened with iCloud sync.
  private static let hasImportedKey = "hasImportedFromICloud"

  init(isEnabled: Bool) {
    activity = SyncActivity(isEnabled: isEnabled, hasImported: UserDefaults.standard.bool(forKey: Self.hasImportedKey))
    guard isEnabled else { return }
    // SwiftData syncs through NSPersistentCloudKitContainer, which posts
    // an event when each setup, download or upload starts and ends.
    observer = NotificationCenter.default.addObserver(
      forName: NSPersistentCloudKitContainer.eventChangedNotification,
      object: nil,
      queue: .main
    ) { [weak self] note in
      guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
        as? NSPersistentCloudKitContainer.Event else { return }
      let id = event.identifier
      let isImport = event.type == .import
      let finished = event.endDate != nil
      let succeeded = event.succeeded
      // Delivered on the main queue, as asked for above.
      MainActor.assumeIsolated {
        guard let self else { return }
        self.activity.record(id: id, isImport: isImport, finished: finished, succeeded: succeeded)
        if self.activity.hasImported { UserDefaults.standard.set(true, forKey: Self.hasImportedKey) }
      }
    }
  }
}

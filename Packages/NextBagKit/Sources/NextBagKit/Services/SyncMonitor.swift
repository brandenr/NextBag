import CoreData
import Foundation
import Observation

/// What iCloud sync is doing, worked out from the sync events the store
/// posts. Pure, so it's tested without a store.
public nonisolated struct SyncActivity: Equatable, Sendable {
  public nonisolated enum State: Equatable, Sendable {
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

  /// The kinds of sync work the store reports.
  public nonisolated enum Operation: Hashable, Sendable {
    case setup
    case download
    case upload
  }

  public let isEnabled: Bool
  private(set) var running: Set<UUID> = []
  private(set) var hasImported = false
  /// Kinds of work whose last try failed. Each clears only when that kind
  /// succeeds, so a download can't hide an upload that's still failing.
  private(set) var failing: Set<Operation> = []

  /// - Parameter hasImported: A download from iCloud finished on an
  ///   earlier launch, so an empty collection really is empty.
  public init(isEnabled: Bool, hasImported: Bool = false) {
    self.isEnabled = isEnabled
    self.hasImported = hasImported
  }

  /// Records an event starting (`finished` false) or ending.
  public mutating func record(id: UUID, operation: Operation, finished: Bool, succeeded: Bool) {
    guard isEnabled else { return }
    if finished {
      running.remove(id)
      if succeeded {
        failing.remove(operation)
        // A download or upload that worked means setup did too.
        if operation != .setup { failing.remove(.setup) }
        if operation == .download { hasImported = true }
      } else {
        failing.insert(operation)
      }
    } else {
      running.insert(id)
    }
  }

  public var state: State {
    guard isEnabled else { return .off }
    if !running.isEmpty { return .syncing }
    if !failing.isEmpty { return .failed }
    return hasImported ? .upToDate : .waiting
  }

  /// What the screens show about sync. Sync events come in bursts, often
  /// changing only which operations are running, so views watch this
  /// instead of every event.
  public nonisolated struct Status: Equatable, Sendable {
    public var state: State
    public var isFirstSyncRunning: Bool
    public var summary: String?
  }

  public var status: Status {
    Status(state: state, isFirstSyncRunning: isFirstSyncRunning, summary: summary)
  }

  /// True while the first download from iCloud is under way, when an empty
  /// store may only mean the sets haven't arrived yet.
  public var isFirstSyncRunning: Bool { isEnabled && !hasImported && !running.isEmpty }

  /// A short line for the collection header and Settings, or nil when
  /// there's nothing worth saying.
  public var summary: String? {
    switch state {
    case .off: String(localized: "Not syncing with iCloud", bundle: .module)
    case .syncing: String(localized: "Syncing with iCloud…", bundle: .module)
    case .failed: String(localized: "iCloud sync didn't finish. It will try again.", bundle: .module)
    case .waiting, .upToDate: nil
    }
  }
}

/// Watches the store's iCloud sync events. One per app, in the environment.
@Observable
public final class SyncMonitor {
  /// Every event lands here; views watch `status`, which changes only when
  /// what they show does, so a burst of sync events doesn't redraw the list.
  @ObservationIgnored private var activity: SyncActivity
  public private(set) var status: SyncActivity.Status
  /// Reads the store's sync events while the monitor lives.
  @ObservationIgnored private var observation: Task<Void, Never>?
  private let defaults: UserDefaults

  /// - Parameters:
  ///   - isEnabled: Whether the store opened with iCloud sync.
  ///   - defaults: Where it remembers that a download finished. Tests pass
  ///     their own, so they leave the app's alone.
  ///   - observesStore: Listens for the store's sync events. Tests turn it
  ///     off and call `record` themselves.
  public init(isEnabled: Bool, defaults: UserDefaults = .standard, observesStore: Bool = true) {
    self.defaults = defaults
    let activity = SyncActivity(isEnabled: isEnabled, hasImported: defaults.bool(forKey: SettingsKey.hasImportedFromICloud))
    self.activity = activity
    status = activity.status
    guard isEnabled, observesStore else { return }
    // SwiftData syncs through NSPersistentCloudKitContainer, which posts
    // an event when each setup, download or upload starts and ends. The
    // sequence is made here, not in the task, so it starts listening now and
    // buffers events posted before the task first runs. The task runs on the
    // main actor, like the monitor, and holds it weakly so it can go away;
    // `deinit` then ends the task.
    let events = NotificationCenter.default.notifications(named: NSPersistentCloudKitContainer.eventChangedNotification)
    observation = Task { @MainActor [weak self] in
      for await note in events {
        guard let self else { return }
        guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
          as? NSPersistentCloudKitContainer.Event else { continue }
        let operation: SyncActivity.Operation = switch event.type {
        case .import: .download
        case .export: .upload
        default: .setup
        }
        record(id: event.identifier, operation: operation, finished: event.endDate != nil, succeeded: event.succeeded)
      }
    }
  }

  deinit {
    observation?.cancel()
  }

  /// Folds in one sync event. Saves that a download finished only the first
  /// time, and publishes a new status only when it differs.
  public func record(id: UUID, operation: SyncActivity.Operation, finished: Bool, succeeded: Bool) {
    let hadImported = activity.hasImported
    activity.record(id: id, operation: operation, finished: finished, succeeded: succeeded)
    if activity.hasImported, !hadImported { defaults.set(true, forKey: SettingsKey.hasImportedFromICloud) }
    let next = activity.status
    if next != status { status = next }
  }
}

import CoreData
import Foundation
import SwiftData

/// Merges wishlist duplicates a moment after each finished download from
/// iCloud, since a set added on two devices while one was offline arrives
/// as a second entry. The app also merges when it becomes active.
@MainActor
public final class WishlistSyncMerger {
  private let context: ModelContext
  private var watcher: Task<Void, Never>?
  private var pending: Task<Void, Never>?

  public init(context: ModelContext) {
    self.context = context
  }

  isolated deinit {
    watcher?.cancel()
    pending?.cancel()
  }

  /// Starts listening. Calling it again does nothing.
  public func start() {
    guard watcher == nil else { return }
    watcher = Task { @MainActor [weak self] in
      let syncEvents = NotificationCenter.default.notifications(named: NSPersistentCloudKitContainer.eventChangedNotification)
      for await note in syncEvents {
        guard let self else { return }
        // Only a finished download can bring a duplicate.
        guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
          as? NSPersistentCloudKitContainer.Event,
          event.type == .import, event.endDate != nil
        else { continue }
        scheduleMerge()
      }
    }
  }

  /// Merges after a short wait; a newer download restarts it, so a burst of
  /// downloads merges once.
  private func scheduleMerge() {
    pending?.cancel()
    pending = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      guard let self else { return }
      Wishlist.mergeDuplicates(context)
    }
  }
}

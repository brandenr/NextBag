import OSLog
import SwiftData
import SwiftUI

/// Deletes that wait a few seconds so they can be undone. Until then the
/// items are only hidden, so Undo needs no store rollback, and a delete
/// that's undone never reaches iCloud. One in the environment per window.
@Observable
final class PendingDeletes {
  struct Pending: Identifiable {
    let id = UUID()
    /// What the Undo toast says, like "Hive Crawler deleted".
    let message: String
    let hidden: Set<PersistentIdentifier>
    let commit: () -> Void
  }

  private(set) var current: Pending?
  @ObservationIgnored private let undoWindow: Duration
  @ObservationIgnored private var timer: Task<Void, Never>?

  init(undoWindow: Duration = .seconds(6)) {
    self.undoWindow = undoWindow
  }

  /// True while the item waits to be deleted, so lists leave it out.
  func isHidden(_ id: PersistentIdentifier) -> Bool {
    current?.hidden.contains(id) == true
  }

  /// Hides the items and deletes them with `commit` once the Undo window
  /// passes. A delete already waiting is finished first.
  func schedule(_ message: String, hiding ids: Set<PersistentIdentifier>, commit: @escaping () -> Void) {
    commitNow()
    let pending = Pending(message: message, hidden: ids, commit: commit)
    current = pending
    let id = pending.id
    timer = Task { [undoWindow] in
      try? await Task.sleep(for: undoWindow)
      guard !Task.isCancelled else { return }
      finish(id)
    }
  }

  /// Brings the items back.
  func undo() {
    timer?.cancel()
    timer = nil
    current = nil
  }

  /// Deletes what's waiting now, as when the app goes to the background.
  func commitNow() {
    timer?.cancel()
    timer = nil
    guard let pending = current else { return }
    current = nil
    pending.commit()
  }

  private func finish(_ id: UUID) {
    guard current?.id == id else { return }
    commitNow()
  }
}

extension ModelContext {
  /// Deletes the models and saves, logging and rolling back if the save
  /// fails. Models already deleted (here, or by sync) are skipped.
  func deleteAndSave(_ models: [any PersistentModel], describing what: String) {
    // A model sync removed meanwhile has no context any more.
    for model in models where !model.isDeleted && model.modelContext != nil {
      delete(model)
    }
    do {
      try save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Deleting \(what, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
      rollback()
    }
  }

  /// Hides the models with Undo offered for a few seconds (`message` on the
  /// toast), then deletes and saves them. Without a `PendingDeletes` in the
  /// window, deletes them at once.
  func deleteWithUndo(
    _ models: [any PersistentModel],
    message: String,
    describing what: String,
    through pendingDeletes: PendingDeletes?
  ) {
    guard let pendingDeletes else {
      deleteAndSave(models, describing: what)
      return
    }
    pendingDeletes.schedule(message, hiding: Set(models.map { $0.persistentModelID })) {
      self.deleteAndSave(models, describing: what)
    }
  }
}

/// The bar that offers Undo after a delete.
struct UndoToast: View {
  let message: String
  var undo: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Text(message)
        .font(.brick(.subheadline, weight: .semibold))
        .foregroundStyle(BrickPalette.ink)
        .lineLimit(2)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button("Undo", action: undo)
        .buttonStyle(.brick(.yellow))
    }
    .padding(.leading, 16)
    .padding(.trailing, 8)
    .padding(.vertical, 8)
    .background(BrickPalette.tile, in: .rect(cornerRadius: BrickMetrics.cornerRadius))
    .overlay {
      RoundedRectangle(cornerRadius: BrickMetrics.cornerRadius)
        .strokeBorder(BrickPalette.socket, lineWidth: 1)
    }
    .frame(maxWidth: 520)
    .accessibilityElement(children: .contain)
    .onAppear {
      let announcement = String(localized: "\(message). Undo is available.")
      AccessibilityNotification.Announcement(announcement).post()
    }
  }
}

extension View {
  /// Shows the Undo toast for the window's pending delete along the bottom.
  func undoToast(for pendingDeletes: PendingDeletes, reduceMotion: Bool) -> some View {
    overlay(alignment: .bottom) {
      if let pending = pendingDeletes.current {
        UndoToast(message: pending.message) { pendingDeletes.undo() }
          .padding(.horizontal)
          .padding(.bottom, 12)
          .id(pending.id)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? BrickMotion.fade : BrickMotion.snap, value: pendingDeletes.current?.id)
  }
}

/// The Undo toast for the window's `PendingDeletes`, read from the
/// environment. For sheets, which cover the toast the window shows.
private struct EnvironmentUndoToast: ViewModifier {
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    if let pendingDeletes {
      content.undoToast(for: pendingDeletes, reduceMotion: reduceMotion)
    } else {
      content
    }
  }
}

extension View {
  /// Shows the Undo toast in a sheet, for a delete made from that sheet.
  func undoToastInSheet() -> some View {
    modifier(EnvironmentUndoToast())
  }
}

extension Sequence where Element: PersistentModel {
  /// The items, leaving out any waiting to be deleted, as every list shows them.
  func leavingOutPendingDeletes(_ pending: PendingDeletes?) -> [Element] {
    guard let pending else { return Array(self) }
    return filter { !pending.isHidden($0.persistentModelID) }
  }
}

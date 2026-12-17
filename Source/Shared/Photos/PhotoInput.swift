import Foundation
import NextBagKit
import Observation
import PhotosUI
import SwiftUI

/// Where a screen's photos come from: the photo library, and on iOS the
/// camera. One per screen (`@State`), shared by the buttons in its rows
/// (`PhotoLibraryButton`, `TakePhotoButton`, `PhotoSourceButtons`) and by
/// `.photoInput(_:onStart:onPhoto:onFinish:)` on the screen itself, which
/// presents the camera and hands each loaded photo to the screen.
///
/// Photos load one at a time and each goes to `onPhoto` before the next
/// loads, so a screen can save each as it arrives. A newer pick, or
/// `cancel()`, stops a load still running; nothing from it is delivered.
@Observable
final class PhotoInput {
  /// What a screen did with one photo.
  enum Outcome: Sendable {
    /// Used; carry on with the next photo.
    case used
    /// Not used; stop, and deliver none of the rest.
    case stop
  }

  /// How one pick or camera shot went.
  struct Summary: Equatable, Sendable {
    /// Photos the screen used.
    var used = 0
    /// Photos that couldn't be loaded or read as an image.
    var failed = 0
  }

  /// What the screen does with photos. Kept together so the library and
  /// the camera deliver the same way.
  struct Handler {
    var onStart: @MainActor () -> Void = {}
    var onPhoto: @MainActor (Data) async -> Outcome
    var onFinish: @MainActor (Summary) -> Void = { _ in }
  }

  /// Loads one photo's bytes; nil when it couldn't be loaded.
  typealias Loader = () async -> Data?

  /// Most photos one library pick may choose. One shows the single-photo
  /// picker.
  let maxSelectionCount: Int
  /// When set, library photos are shrunk to a JPEG at most this many pixels
  /// across, off the main actor, before the screen gets them. Camera shots
  /// are taken at this size (`ImageDownscaler.storageEdge` when nil).
  let maxEdge: Int?

  /// The library picker's selection. Setting it starts a load (through the
  /// screen's `.photoInput`), which clears it again.
  var pickerItems: [PhotosPickerItem] = []
  /// Whether the camera is showing (iOS).
  var isShowingCamera = false
  /// True from a pick until its last photo has been handled.
  private(set) var isLoading = false
  /// The last finished pick or shot; reset as the next one starts.
  private(set) var lastSummary = Summary()

  /// Counts loads, so only the newest one updates the state.
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var loadTask: Task<Void, Never>?

  init(maxSelectionCount: Int = 1, maxEdge: Int? = nil) {
    self.maxSelectionCount = max(1, maxSelectionCount)
    self.maxEdge = maxEdge
  }

  /// Whether the last pick had a photo that couldn't be loaded.
  var loadFailed: Bool { lastSummary.failed > 0 }

  /// The size camera shots are taken at.
  var cameraEdge: Int { maxEdge ?? ImageDownscaler.storageEdge }

  func takePhoto() { isShowingCamera = true }

  /// Stops a load still running; none of its photos are delivered.
  func cancel() {
    loadTask?.cancel()
    loadTask = nil
    generation += 1
    isLoading = false
  }

  /// Starts loading the picked library items, cancelling any load before.
  func loadPicked(_ items: [PhotosPickerItem], handler: Handler) {
    pickerItems = []
    guard !items.isEmpty else { return }
    let loaders = items.map { item -> Loader in { await item.loadImageData() } }
    start(loaders, resizes: true, handler: handler)
  }

  /// Hands over a camera shot, already sized by the camera.
  func deliverCameraPhoto(_ data: Data, handler: Handler) {
    start([{ data }], resizes: false, handler: handler)
  }

  private func start(_ loaders: [Loader], resizes: Bool, handler: Handler) {
    loadTask?.cancel()
    loadTask = Task { await run(loaders, resizes: resizes, handler: handler) }
  }

  /// Loads each photo in turn and hands it to the screen. Returns what
  /// happened; a load cancelled or overtaken by a newer one stops early and
  /// calls neither `onFinish` nor updates `lastSummary`.
  @discardableResult
  func run(_ loaders: [Loader], resizes: Bool = true, handler: Handler) async -> Summary {
    // A load cancelled before it began must not touch the state: `cancel()`
    // already reset it, and a newer load may be running.
    guard !Task.isCancelled else { return Summary() }
    generation += 1
    let current = generation
    isLoading = true
    lastSummary = Summary()
    handler.onStart()
    defer {
      if generation == current { isLoading = false }
    }
    var summary = Summary()
    for loader in loaders {
      var data = await loader()
      if resizes, let maxEdge, let loaded = data {
        data = await Self.downscaled(loaded, maxEdge: maxEdge)
      }
      guard !Task.isCancelled, generation == current else { return summary }
      guard let data else {
        summary.failed += 1
        continue
      }
      guard await handler.onPhoto(data) == .used else { break }
      summary.used += 1
    }
    guard !Task.isCancelled, generation == current else { return summary }
    lastSummary = summary
    handler.onFinish(summary)
    return summary
  }

  /// A full-size photo is several MB; shrinking it on the main actor
  /// stalls the screen.
  @concurrent
  nonisolated private static func downscaled(_ data: Data, maxEdge: Int) async -> Data? {
    ImageDownscaler.jpeg(from: data, maxEdge: maxEdge)
  }
}

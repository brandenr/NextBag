import Foundation
import Observation
#if os(iOS)
import CoreMotion
#endif

/// Reads which way gravity pulls while spilled bricks are on screen. One
/// per app, because Apple recommends a single `CMMotionManager`; each
/// window says whether it has bricks out under its own ID, and the sensor
/// runs only while one does. Macs have no motion sensor, so `isAvailable`
/// is false there.
@MainActor
@Observable
final class BrickMotionMonitor {
  /// Latest gravity while the sensor runs. Read every frame by the spill
  /// scene, so changes aren't observed.
  @ObservationIgnored private(set) var gravity: DeviceGravity?

  @ObservationIgnored private var windowsNeedingGravity: Set<UUID> = []

  #if os(iOS)
  private let manager = CMMotionManager()
  #endif

  /// Whether this device can sense tilt.
  var isAvailable: Bool {
    #if os(iOS)
    return manager.isDeviceMotionAvailable
    #else
    return false
    #endif
  }

  /// Records whether a window has bricks out; pass `false` when it goes away.
  func setNeedsGravity(_ needsGravity: Bool, for id: UUID) {
    if needsGravity {
      windowsNeedingGravity.insert(id)
    } else {
      windowsNeedingGravity.remove(id)
    }
    refresh()
  }

  private func refresh() {
    #if os(iOS)
    guard manager.isDeviceMotionAvailable else { return }
    guard !windowsNeedingGravity.isEmpty else {
      if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
      gravity = nil
      return
    }
    guard !manager.isDeviceMotionActive else { return }
    manager.deviceMotionUpdateInterval = 1.0 / 60
    manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
      guard let self, let motion else { return }
      let sample = DeviceGravity(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z)
      // Updates arrive on the main queue.
      MainActor.assumeIsolated {
        self.gravity = sample
      }
    }
    #endif
  }
}

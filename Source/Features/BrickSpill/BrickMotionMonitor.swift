import Foundation
import Observation
#if os(iOS)
import CoreMotion
#endif

/// Watches the device's motion: for shakes while a window wants them, and
/// for gravity while bricks are on screen. One per app, because Apple
/// recommends a single `CMMotionManager`; each window registers what it
/// needs under its own ID. Sensors run only while someone needs them.
/// Macs have no motion sensor, so `isAvailable` is false there.
@MainActor
@Observable
final class BrickMotionMonitor {
  /// What one window needs from the sensors.
  struct Needs: Equatable, Sendable {
    var shakes = false
    var gravity = false

    static let none = Needs()
  }

  /// Counts shakes. Watch it for changes to react to a shake.
  private(set) var shakes = 0

  /// Latest gravity while the sensor runs, so a spill knows the tilt from
  /// its first brick. Read every frame by the spill scene, so changes
  /// aren't observed.
  @ObservationIgnored private(set) var gravity: DeviceGravity?

  @ObservationIgnored private var needs: [UUID: Needs] = [:]
  @ObservationIgnored private var detector = ShakeDetector()

  #if os(iOS)
  private let manager = CMMotionManager()
  #endif

  /// Whether this device can sense shakes and tilt.
  var isAvailable: Bool {
    #if os(iOS)
    return manager.isDeviceMotionAvailable
    #else
    return false
    #endif
  }

  /// Records what a window needs; pass `.none` when it goes away.
  func setNeeds(_ windowNeeds: Needs, for id: UUID) {
    needs[id] = windowNeeds == .none ? nil : windowNeeds
    refresh()
  }

  private var wantsShakes: Bool { needs.values.contains { $0.shakes } }
  private var wantsGravity: Bool { needs.values.contains { $0.gravity } }

  private func refresh() {
    #if os(iOS)
    guard manager.isDeviceMotionAvailable else { return }
    guard wantsShakes || wantsGravity else {
      if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
      gravity = nil
      return
    }
    // Smooth enough to follow the tilt while bricks are out; a slower
    // rate is plenty to catch a shake.
    manager.deviceMotionUpdateInterval = wantsGravity ? 1.0 / 60 : 1.0 / 30
    guard !manager.isDeviceMotionActive else { return }
    manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
      guard let self, let motion else { return }
      let acceleration = motion.userAcceleration
      let sample = DeviceGravity(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z)
      let magnitude = (acceleration.x * acceleration.x + acceleration.y * acceleration.y + acceleration.z * acceleration.z).squareRoot()
      let time = motion.timestamp
      // Updates arrive on the main queue.
      MainActor.assumeIsolated {
        self.receive(gravity: sample, acceleration: magnitude, at: time)
      }
    }
    #endif
  }

  private func receive(gravity sample: DeviceGravity, acceleration: Double, at time: Double) {
    gravity = sample
    if wantsShakes, detector.add(magnitude: acceleration, at: time) {
      shakes += 1
    }
  }
}

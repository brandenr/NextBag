import CoreGraphics
import Foundation

// Pure rules for spilled bricks, kept apart from SpriteKit and
// Core Motion so they can be tested on every platform. Screen vectors use
// SpriteKit's axes: x to the right, y up, in units of g.

/// Gravity measured by the device, in g, along the device's own axes:
/// x toward the right edge, y toward the top edge, z out of the screen
/// (Core Motion's `CMDeviceMotion.gravity`).
nonisolated struct DeviceGravity: Equatable, Sendable {
  var x: Double
  var y: Double
  var z: Double
}

/// Which way the interface is turned, mirroring `UIInterfaceOrientation`
/// so the math doesn't need UIKit.
nonisolated enum SpillScreenOrientation: Equatable, Sendable, CaseIterable {
  case portrait
  case portraitUpsideDown
  /// Home edge on the left: the device is turned clockwise.
  case landscapeLeft
  /// Home edge on the right: the device is turned counterclockwise.
  case landscapeRight
}

/// The screen's four edges, used as walls that open and close.
nonisolated struct SpillEdges: OptionSet, Hashable, Sendable {
  let rawValue: Int

  static let top = SpillEdges(rawValue: 1 << 0)
  static let bottom = SpillEdges(rawValue: 1 << 1)
  static let left = SpillEdges(rawValue: 1 << 2)
  static let right = SpillEdges(rawValue: 1 << 3)
  static let all: SpillEdges = [.top, .bottom, .left, .right]
}

nonisolated enum SpillGravity {
  /// Gravity on the screen as drawn, from the device's gravity and the
  /// interface orientation. The z part is dropped: lying flat, gravity
  /// presses into the glass and nothing slides.
  static func screenVector(_ gravity: DeviceGravity, orientation: SpillScreenOrientation) -> CGVector {
    let x = CGFloat(gravity.x)
    let y = CGFloat(gravity.y)
    return switch orientation {
    case .portrait: CGVector(dx: x, dy: y)
    case .portraitUpsideDown: CGVector(dx: -x, dy: -y)
    case .landscapeLeft: CGVector(dx: y, dy: -x)
    case .landscapeRight: CGVector(dx: -y, dy: x)
    }
  }

  /// How far the screen is tipped toward upright: 0 lying flat, 1 standing.
  static func tilt(_ vector: CGVector) -> CGFloat {
    min(1, hypot(vector.dx, vector.dy))
  }

  /// Sliding friction, as a rate per second (applied by `damped`). Lying
  /// flat it stands in for the table under the phone, so bricks skid to a
  /// stop; held upright they only meet air.
  static func linearDamping(tilt: CGFloat) -> CGFloat {
    let clamped = min(1, max(0, tilt))
    return SpillTuning.flatDamping * (1 - clamped) + SpillTuning.uprightDamping * clamped
  }

  /// The edge new bricks pour in from: the one gravity points away from,
  /// so they fall across the whole screen. Nearly flat, they come in from
  /// the top.
  static func spawnEdge(for gravity: CGVector) -> SpillEdges {
    guard tilt(gravity) >= SpillTuning.minimumSpawnTilt else { return .top }
    if abs(gravity.dy) >= abs(gravity.dx) {
      return gravity.dy <= 0 ? .top : .bottom
    }
    return gravity.dx <= 0 ? .right : .left
  }

  /// A point just inside `edge`, `fraction` (0...1) of the way along it.
  static func spawnPoint(edge: SpillEdges, fraction: CGFloat, in bounds: CGRect, inset: CGFloat) -> CGPoint {
    let along = min(1, max(0, fraction))
    let x = bounds.minX + inset + (bounds.width - inset * 2) * along
    let y = bounds.minY + inset + (bounds.height - inset * 2) * along
    switch edge {
    case .bottom: return CGPoint(x: x, y: bounds.minY + inset)
    case .left: return CGPoint(x: bounds.minX + inset, y: y)
    case .right: return CGPoint(x: bounds.maxX - inset, y: y)
    default: return CGPoint(x: x, y: bounds.maxY - inset)
    }
  }

  /// A velocity after `step` seconds of drag at `rate` per second. Applied
  /// by hand because SpriteKit's own `linearDamping` only goes up to 1,
  /// too little to stop a brick skidding across glass.
  static func damped(_ velocity: CGVector, rate: CGFloat, step: Double) -> CGVector {
    let factor = CGFloat(exp(-Double(max(0, rate)) * max(0, step)))
    return CGVector(dx: velocity.dx * factor, dy: velocity.dy * factor)
  }

  /// The speed a dragged brick leaves the finger with: the finger's own
  /// speed over its last moves. Zero once it had stopped before lifting,
  /// so a brick set down gently stays put.
  static func releaseVelocity(samples: [PointerSample], releasedAt time: Double, window: Double = SpillTuning.flickWindow) -> CGVector {
    guard let last = samples.last, time - last.time <= window else { return .zero }
    guard let first = samples.first(where: { last.time - $0.time <= window }) else { return .zero }
    let elapsed = last.time - first.time
    guard elapsed > 0.001 else { return .zero }
    return CGVector(
      dx: (last.point.x - first.point.x) / CGFloat(elapsed),
      dy: (last.point.y - first.point.y) / CGFloat(elapsed)
    )
  }

  /// How many bricks one spill adds without going over the cap.
  static func bricksToAdd(current: Int, perSpill: Int = SpillTuning.bricksPerSpill, cap: Int = SpillTuning.maximumBricks) -> Int {
    max(0, min(perSpill, cap - current))
  }

  /// A velocity no faster than `limit` points per second, same direction.
  static func clamped(_ velocity: CGVector, to limit: CGFloat) -> CGVector {
    let speed = hypot(velocity.dx, velocity.dy)
    guard speed > limit, speed > 0 else { return velocity }
    let scale = limit / speed
    return CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale)
  }
}

/// Where a finger or pointer was, and when (seconds).
nonisolated struct PointerSample: Equatable, Sendable {
  var point: CGPoint
  var time: Double
}

/// How gravity pulls on spilled bricks, and which walls hold them in.
nonisolated enum SpillField: Equatable, Sendable {
  /// From the device's tilt: gravity on the screen in g. Walls open on the
  /// edges gravity pulls hard toward (see `SpillEdgeGate`).
  case tilt(CGVector)
  /// No motion sensor (a Mac, the simulator): bricks drop to the bottom
  /// and pile up there.
  case resting
  /// An iPhone Duo standing in tabletop posture: bricks fall down the
  /// upright half and stop on the half lying flat below `hingeY`
  /// (scene coordinates, y up).
  case tabletop(hingeY: CGFloat)

  /// Gravity at a point, in g.
  func gravity(at point: CGPoint) -> CGVector {
    switch self {
    case .tilt(let vector): vector
    case .resting: CGVector(dx: 0, dy: -1)
    case .tabletop(let hingeY): point.y > hingeY ? CGVector(dx: 0, dy: -1) : .zero
    }
  }
}

/// Opens a wall once gravity pulls hard toward it, so tipped bricks fall
/// out of that side, and closes it again once the device levels off. The
/// gap between the two thresholds stops a wall flickering at the boundary.
nonisolated struct SpillEdgeGate: Sendable {
  /// Pull toward an edge, in g, that opens it: about 33° from flat.
  var openAt: CGFloat = 0.55
  /// Pull below which an open edge closes again.
  var closeAt: CGFloat = 0.4
  private(set) var open: SpillEdges = []

  @discardableResult
  mutating func update(with gravity: CGVector) -> SpillEdges {
    let pulls: [(SpillEdges, CGFloat)] = [
      (.bottom, -gravity.dy), (.top, gravity.dy), (.left, -gravity.dx), (.right, gravity.dx),
    ]
    for (edge, pull) in pulls {
      if pull >= openAt {
        open.insert(edge)
      } else if pull < closeAt {
        open.remove(edge)
      }
    }
    return open
  }

  mutating func reset() {
    open = []
  }
}

/// Spots a deliberate shake in a stream of user-acceleration samples: a
/// few sharp jolts close together. Putting the phone down or walking makes
/// one jolt or gentle ones, which don't count.
nonisolated struct ShakeDetector: Sendable {
  /// User acceleration, in g, that counts as a jolt.
  var threshold = 1.25
  /// Acceleration must drop below this before the next jolt counts, so one
  /// long jolt isn't counted many times.
  var releaseThreshold = 0.7
  /// Jolts needed within `window`.
  var joltsNeeded = 3
  /// Seconds the jolts must fall within.
  var window = 0.9
  /// Seconds after a shake before another can start.
  var cooldown = 1.2

  private var joltTimes: [Double] = []
  private var isArmed = true
  private var lastShake = -Double.infinity

  /// Feeds one sample (acceleration magnitude in g, time in seconds) and
  /// returns true when it completes a shake.
  mutating func add(magnitude: Double, at time: Double) -> Bool {
    guard isArmed else {
      if magnitude < releaseThreshold { isArmed = true }
      return false
    }
    guard magnitude >= threshold else { return false }
    isArmed = false
    guard time - lastShake >= cooldown else { return false }
    joltTimes.append(time)
    joltTimes.removeAll { time - $0 > window }
    guard joltTimes.count >= joltsNeeded else { return false }
    joltTimes.removeAll()
    lastShake = time
    return true
  }
}

/// Numbers that set how the spill feels.
nonisolated enum SpillTuning {
  /// Longest a spill waits for the tilt sensor's first reading, in seconds.
  static let sensorWait = 0.3
  static let bricksPerSpill = 14
  /// Most bricks on screen at once, to keep the physics cheap.
  static let maximumBricks = 60
  /// Seconds without a touch or a shake before the bricks tidy themselves away.
  static let idleClearDelay: Double = 20
  /// Below this tilt, bricks pour in from the top.
  static let minimumSpawnTilt: CGFloat = 0.3
  /// Drag per second lying flat and held upright (see `SpillGravity.damped`).
  static let flatDamping: CGFloat = 1.6
  static let uprightDamping: CGFloat = 0.15
  /// Seconds of finger movement that set a flick's speed.
  static let flickWindow: Double = 0.1
  /// SpriteKit's scale: 150 points to a meter, so 1 g is 9.8 m/s².
  static let pointsPerMeter: CGFloat = 150
  static let standardGravity: CGFloat = 9.8
  /// Fastest a flicked brick may travel, in points per second, so it
  /// can't tunnel through a wall.
  static let maximumSpeed: CGFloat = 2400
  /// Sudden change in a brick's speed, in points per second, that counts
  /// as a knock worth a haptic tap.
  static let impactSpeedChange: CGFloat = 260
  /// Shortest gap between haptic taps, in seconds.
  static let impactHapticInterval: Double = 0.08
  /// Radius of the invisible disc that follows a finger and pushes bricks.
  static let fingerRadius: CGFloat = 24
  /// How far outside a brick a touch can land and still grab it.
  static let grabSlop: CGFloat = 14
}

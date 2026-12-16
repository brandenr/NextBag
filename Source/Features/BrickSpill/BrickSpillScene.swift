import SpriteKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// One spilled brick: a physics body carrying the drawn brick. The drawing
/// is a child so it can scale as it drops in without resizing the body.
/// Remembers last frame's velocity, so a sudden change shows a knock.
@MainActor
final class SpillBrickNode: SKNode {
  let sprite: SKSpriteNode
  var lastVelocity = CGVector.zero

  /// Full opacity, or less for translucent parts.
  let opacity: CGFloat

  init(piece: SpillPiece, texture: SKTexture?) {
    let size = piece.shape.size
    sprite = SKSpriteNode(
      texture: texture,
      color: texture == nil ? SKColor(Color(rgb: piece.color.rgb)) : .clear,
      size: size
    )
    opacity = piece.color.isTranslucent ? 0.72 : 1
    super.init()
    addChild(sprite)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }
}

/// Bricks poured over the app. Gravity is applied here each frame rather
/// than by the physics world, so it can differ across the screen (an
/// iPhone Duo in tabletop posture). Walls on the screen's edges open when
/// the device tips toward them, so bricks fall out; held flat they stay.
/// A finger either grabs the brick under it, so the brick follows and is
/// flicked on release, or pushes bricks aside as an invisible disc.
@MainActor
final class BrickSpillScene: SKScene {
  /// Where gravity comes from.
  enum GravityMode: Equatable {
    /// The device's motion sensor, read from `motion` every frame.
    case sensor
    /// Straight down, with every wall closed, for devices without a sensor.
    case resting
    /// iPhone Duo tabletop posture. `hingeMidY` is measured from the top of
    /// the scene, as SwiftUI lays it out.
    case tabletop(hingeMidY: CGFloat)
  }

  weak var motion: BrickMotionMonitor?
  var gravityMode: GravityMode = .resting
  /// Called once the last brick has gone, so the owner can remove the scene.
  var onEmpty: (@MainActor () -> Void)?

  private enum Category {
    static let brick: UInt32 = 1 << 0
    static let wall: UInt32 = 1 << 1
    static let finger: UInt32 = 1 << 2
  }

  private struct Pointer {
    var target: CGPoint
    /// The brick being dragged, or `nil` when the finger pushes instead.
    var brick: SpillBrickNode?
    var finger: SKNode?
    /// Recent positions, for the speed of a flick.
    var samples: [PointerSample] = []

    mutating func record(_ point: CGPoint, at time: Double) {
      target = point
      samples.append(PointerSample(point: point, time: time))
      samples.removeAll { time - $0.time > SpillTuning.flickWindow * 2 }
    }
  }

  private struct TextureKey: Hashable {
    var shape: SpillShape
    var rgb: UInt32
  }

  /// Drawn once per app run and shared by every spill.
  private static var textures: [TextureKey: SKTexture] = [:]
  private static let mousePointer: AnyHashable = "mouse"

  private let brickLayer = SKNode()
  private var walls: [SpillEdges: SKNode] = [:]
  private var gate = SpillEdgeGate()
  private var openEdges: SpillEdges = []
  private var pointers: [AnyHashable: Pointer] = [:]
  /// Bricks still to pour, chosen when the spill began.
  private var pendingPieces: [SpillPiece] = []
  private var nextSpawnTime: TimeInterval?
  /// When pouring began waiting for the sensor's first reading.
  private var sensorWaitStart: TimeInterval?
  private var lastUpdate: TimeInterval?
  /// `nil` means "just now": stamped with the next frame's time.
  private var lastInteraction: TimeInterval?
  private var lastImpactHaptic: TimeInterval = 0
  private var isClearing = false
  private var hasBricks = false
  #if os(iOS)
  private var impactGenerator: UIImpactFeedbackGenerator?
  #endif

  override init(size: CGSize) {
    super.init(size: size)
    backgroundColor = .clear
    scaleMode = .resizeFill
    physicsWorld.gravity = .zero
    isUserInteractionEnabled = true
    addChild(brickLayer)
    for edge: SpillEdges in [.top, .bottom, .left, .right] {
      let wall = SKNode()
      addChild(wall)
      walls[edge] = wall
    }
    layoutWalls()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func didMove(to view: SKView) {
    super.didMove(to: view)
    layoutWalls()
    #if os(iOS)
    impactGenerator = UIImpactFeedbackGenerator(style: .light, view: view)
    impactGenerator?.prepare()
    #endif
  }

  override func didChangeSize(_ oldSize: CGSize) {
    super.didChangeSize(oldSize)
    layoutWalls()
  }

  // MARK: Spilling and clearing

  /// Pours in another handful of bricks from a palette, up to the cap.
  func spill(_ palette: SpillPalette) {
    isClearing = false
    lastInteraction = nil
    let count = SpillGravity.bricksToAdd(current: brickLayer.children.count + pendingPieces.count)
    for _ in 0..<count {
      if let piece = palette.piece(at: .random(in: 0..<1)) { pendingPieces.append(piece) }
    }
  }

  /// Fades every brick away; `onEmpty` follows.
  func clear() {
    isClearing = true
    pendingPieces.removeAll()
    nextSpawnTime = nil
    for pointer in pointers.values { pointer.finger?.removeFromParent() }
    pointers.removeAll()
    for case let brick as SpillBrickNode in brickLayer.children where brick.physicsBody != nil {
      brick.physicsBody = nil
      brick.run(.sequence([
        .group([.fadeOut(withDuration: 0.25), .scale(to: 0.6, duration: 0.25)]),
        .removeFromParent(),
      ]))
    }
  }

  // MARK: Frame loop

  override func update(_ currentTime: TimeInterval) {
    let step = min(max(currentTime - (lastUpdate ?? currentTime), 1.0 / 240), 1.0 / 20)
    lastUpdate = currentTime
    if lastInteraction == nil { lastInteraction = currentTime }
    // The scene starts tiny until the view lays it out.
    guard size.width > 40, size.height > 40 else { return }

    let field = currentField()
    updateWalls(for: field)
    releasePendingBricks(at: currentTime, field: field)
    steerPointers(step: step)
    moveBricks(field: field, step: step, now: currentTime)

    if !isClearing, hasBricks, pointers.isEmpty, let lastInteraction,
       currentTime - lastInteraction > SpillTuning.idleClearDelay {
      clear()
    }
    // Also when cleared before the first brick arrived, so an empty
    // overlay never sits over the app taking touches.
    if hasBricks || isClearing, brickLayer.children.isEmpty, pendingPieces.isEmpty {
      hasBricks = false
      isClearing = false
      // Each set brings its own colors, so drawn bricks aren't kept between spills.
      Self.textures.removeAll()
      onEmpty?()
    }
  }

  private func currentField() -> SpillField {
    switch gravityMode {
    case .resting:
      return .resting
    case .tabletop(let hingeMidY):
      return .tabletop(hingeY: size.height - hingeMidY)
    case .sensor:
      // Until the first reading, treat the device as lying flat.
      guard let gravity = motion?.gravity else { return .tilt(.zero) }
      return .tilt(SpillGravity.screenVector(gravity, orientation: screenOrientation))
    }
  }

  private var screenOrientation: SpillScreenOrientation {
    #if os(iOS)
    switch view?.window?.windowScene?.effectiveGeometry.interfaceOrientation {
    case .portraitUpsideDown?: return .portraitUpsideDown
    case .landscapeLeft?: return .landscapeLeft
    case .landscapeRight?: return .landscapeRight
    default: return .portrait
    }
    #else
    return .portrait
    #endif
  }

  private func moveBricks(field: SpillField, step: TimeInterval, now: TimeInterval) {
    let bounds = CGRect(origin: .zero, size: size)
    let acceleration = SpillTuning.standardGravity * SpillTuning.pointsPerMeter
    let held = Set(pointers.values.compactMap(\.brick).map { ObjectIdentifier($0) })
    var hardestKnock: (change: CGFloat, at: CGPoint)?

    for case let brick as SpillBrickNode in brickLayer.children {
      guard let body = brick.physicsBody else { continue }
      guard bounds.intersects(brick.calculateAccumulatedFrame()) else {
        // Fell out through an open edge.
        releasePointers(holding: brick)
        brick.removeFromParent()
        continue
      }
      if !held.contains(ObjectIdentifier(brick)) {
        let change = hypot(body.velocity.dx - brick.lastVelocity.dx, body.velocity.dy - brick.lastVelocity.dy)
        if change >= SpillTuning.impactSpeedChange, change > (hardestKnock?.change ?? 0) {
          hardestKnock = (change, brick.position)
        }
        let gravity = field.gravity(at: brick.position)
        body.velocity.dx += gravity.dx * acceleration * step
        body.velocity.dy += gravity.dy * acceleration * step
        let drag = SpillGravity.linearDamping(tilt: SpillGravity.tilt(gravity))
        body.velocity = SpillGravity.damped(body.velocity, rate: drag, step: step)
      }
      body.velocity = SpillGravity.clamped(body.velocity, to: SpillTuning.maximumSpeed)
      brick.lastVelocity = body.velocity
    }

    if let hardestKnock, now - lastImpactHaptic >= SpillTuning.impactHapticInterval {
      lastImpactHaptic = now
      playKnock(strength: min(1, max(0.3, hardestKnock.change / 1400)), at: hardestKnock.at)
    }
  }

  private func playKnock(strength: CGFloat, at point: CGPoint) {
    #if os(iOS)
    guard let view, let impactGenerator else { return }
    impactGenerator.impactOccurred(intensity: strength, at: view.convert(point, from: self))
    #endif
  }

  private func releasePendingBricks(at time: TimeInterval, field: SpillField) {
    guard !pendingPieces.isEmpty else {
      nextSpawnTime = nil
      sensorWaitStart = nil
      return
    }
    // The sensor starts with the first spill, so give it a moment: without
    // a reading, an upright phone would pour as if it lay flat.
    if gravityMode == .sensor, motion?.gravity == nil {
      let start = sensorWaitStart ?? time
      sensorWaitStart = start
      if time - start < SpillTuning.sensorWait { return }
    }
    var spawnTime = nextSpawnTime ?? time
    // A short stagger, so the bricks pour rather than appear at once.
    while !pendingPieces.isEmpty, time >= spawnTime {
      spawnBrick(pendingPieces.removeFirst(), field: field)
      spawnTime += 0.045
    }
    nextSpawnTime = spawnTime
  }

  private func spawnBrick(_ piece: SpillPiece, field: SpillField) {
    let bounds = CGRect(origin: .zero, size: size)
    let shape = piece.shape
    let brick = SpillBrickNode(piece: piece, texture: Self.texture(for: piece))
    let gravity = field.gravity(at: CGPoint(x: bounds.midX, y: bounds.maxY - 1))
    let inset = max(shape.size.width, shape.size.height)

    var velocity = CGVector.zero
    if SpillGravity.tilt(gravity) < SpillTuning.minimumSpawnTilt {
      // Lying flat: bricks drop onto the glass anywhere, from above.
      brick.position = CGPoint(
        x: CGFloat.random(in: bounds.minX + inset...max(bounds.minX + inset, bounds.maxX - inset)),
        y: CGFloat.random(in: bounds.minY + inset...max(bounds.minY + inset, bounds.maxY - inset))
      )
      velocity = CGVector(dx: .random(in: -60...60), dy: .random(in: -60...60))
      brick.sprite.setScale(1.6)
      brick.sprite.alpha = 0
      brick.sprite.run(.group([.scale(to: 1, duration: 0.2), .fadeAlpha(to: brick.opacity, duration: 0.12)]))
    } else {
      // Tipped: bricks pour in from the edge gravity points away from.
      let edge = SpillGravity.spawnEdge(for: gravity)
      brick.position = SpillGravity.spawnPoint(edge: edge, fraction: .random(in: 0...1), in: bounds, inset: inset)
      let inward = Self.inward(from: edge)
      let speed = CGFloat.random(in: 120...320)
      let sideways = CGFloat.random(in: -120...120)
      velocity = CGVector(dx: inward.dx * speed + inward.dy * sideways, dy: inward.dy * speed + inward.dx * sideways)
      brick.sprite.alpha = 0
      brick.sprite.run(.fadeAlpha(to: brick.opacity, duration: 0.1))
    }
    brick.zRotation = .random(in: -0.5...0.5)

    let body = SKPhysicsBody(rectangleOf: shape.bodySize, center: shape.bodyCenter)
    body.categoryBitMask = Category.brick
    body.collisionBitMask = Category.brick | Category.wall | Category.finger
    body.contactTestBitMask = 0
    body.affectedByGravity = false
    body.usesPreciseCollisionDetection = true
    body.friction = 0.5
    body.restitution = 0.25
    body.angularDamping = 0.8
    // Drag is applied each frame in `moveBricks`, which can go past
    // SpriteKit's 0...1 range.
    body.linearDamping = 0
    body.velocity = velocity
    body.angularVelocity = .random(in: -4...4)
    brick.physicsBody = body
    brick.lastVelocity = velocity

    brickLayer.addChild(brick)
    hasBricks = true
  }

  private static func inward(from edge: SpillEdges) -> CGVector {
    switch edge {
    case .bottom: CGVector(dx: 0, dy: 1)
    case .left: CGVector(dx: 1, dy: 0)
    case .right: CGVector(dx: -1, dy: 0)
    default: CGVector(dx: 0, dy: -1)
    }
  }

  /// The piece drawn by `BrickSurface`, so spilled bricks match the rest
  /// of the app. Tiles are drawn as bricks with the studs cut off. `nil` if
  /// drawing fails; the brick then shows as a plain block.
  private static func texture(for piece: SpillPiece) -> SKTexture? {
    let shape = piece.shape
    let key = TextureKey(shape: shape, rgb: piece.color.rgb)
    if let cached = textures[key] { return cached }
    let finish = BrickFinish(fill: Color(rgb: piece.color.rgb), shade: Color(rgb: piece.color.shadeRGB))
    let drawnHeight = shape.hasStuds ? shape.size.height : shape.size.height + BrickMetrics.studHeight
    let renderer = ImageRenderer(
      content: BrickSurface(finish: finish, studCount: shape.studs, cornerRadius: shape.cornerRadius)
        .frame(width: shape.size.width, height: drawnHeight)
        .frame(width: shape.size.width, height: shape.size.height, alignment: .bottom)
        .clipped()
    )
    renderer.scale = 3
    guard let image = renderer.cgImage else { return nil }
    let texture = SKTexture(cgImage: image)
    textures[key] = texture
    return texture
  }

  // MARK: Walls

  private func layoutWalls() {
    let bottomLeft = CGPoint.zero
    let bottomRight = CGPoint(x: size.width, y: 0)
    let topLeft = CGPoint(x: 0, y: size.height)
    let topRight = CGPoint(x: size.width, y: size.height)
    for (edge, wall) in walls {
      let ends: (CGPoint, CGPoint) = switch edge {
      case .bottom: (bottomLeft, bottomRight)
      case .left: (bottomLeft, topLeft)
      case .right: (bottomRight, topRight)
      default: (topLeft, topRight)
      }
      let body = SKPhysicsBody(edgeFrom: ends.0, to: ends.1)
      body.friction = 0.4
      body.restitution = 0.2
      wall.physicsBody = body
    }
    applyOpenEdges()
  }

  private func updateWalls(for field: SpillField) {
    let open: SpillEdges
    if case .tilt(let vector) = field {
      open = gate.update(with: vector)
    } else {
      gate.reset()
      open = []
    }
    guard open != openEdges else { return }
    openEdges = open
    applyOpenEdges()
  }

  /// An open wall keeps its body but stops matching the bricks' collision
  /// mask, so they pass straight through.
  private func applyOpenEdges() {
    for (edge, wall) in walls {
      wall.physicsBody?.categoryBitMask = openEdges.contains(edge) ? 0 : Category.wall
    }
  }

  // MARK: Pointers

  /// A touch or click began. Grabs the brick under it, else pushes.
  func pointerBegan(_ id: AnyHashable, at point: CGPoint, time: Double) {
    lastInteraction = nil
    let isHeld = { (brick: SpillBrickNode) in self.pointers.values.contains { $0.brick === brick } }
    if let brick = nearestBrick(to: point), !isHeld(brick) {
      brick.zPosition = 1
      pointers[id] = Pointer(target: point, brick: brick, finger: nil, samples: [PointerSample(point: point, time: time)])
    } else {
      let finger = SKNode()
      finger.position = point
      let body = SKPhysicsBody(circleOfRadius: SpillTuning.fingerRadius)
      body.categoryBitMask = Category.finger
      // Bricks bounce off the finger; the finger goes where it's moved.
      body.collisionBitMask = 0
      body.contactTestBitMask = 0
      body.affectedByGravity = false
      body.allowsRotation = false
      body.density = 40
      body.linearDamping = 0
      finger.physicsBody = body
      addChild(finger)
      pointers[id] = Pointer(target: point, brick: nil, finger: finger, samples: [PointerSample(point: point, time: time)])
    }
  }

  func pointerMoved(_ id: AnyHashable, to point: CGPoint, time: Double) {
    lastInteraction = nil
    pointers[id]?.record(point, at: time)
  }

  /// A touch or click ended. A dragged brick leaves at the finger's speed
  /// over its last moves, so a quick swipe flicks it.
  func pointerEnded(_ id: AnyHashable, at point: CGPoint, time: Double) {
    lastInteraction = nil
    guard var pointer = pointers.removeValue(forKey: id) else { return }
    pointer.finger?.removeFromParent()
    guard let brick = pointer.brick else { return }
    brick.zPosition = 0
    pointer.record(point, at: time)
    if let body = brick.physicsBody {
      let flick = SpillGravity.releaseVelocity(samples: pointer.samples, releasedAt: time)
      body.velocity = SpillGravity.clamped(flick, to: SpillTuning.maximumSpeed)
      brick.lastVelocity = body.velocity
    }
  }

  private func steerPointers(step: TimeInterval) {
    for pointer in pointers.values {
      // Moving each body at the speed that reaches the finger this frame
      // keeps collisions working. Release speed comes from the finger.
      if let brick = pointer.brick, let body = brick.physicsBody {
        body.velocity = SpillGravity.clamped(velocity(from: brick.position, to: pointer.target, step: step), to: SpillTuning.maximumSpeed)
        body.angularVelocity *= 0.9
      }
      if let finger = pointer.finger, let body = finger.physicsBody {
        body.velocity = velocity(from: finger.position, to: pointer.target, step: step)
      }
    }
  }

  private func velocity(from position: CGPoint, to target: CGPoint, step: TimeInterval) -> CGVector {
    CGVector(dx: (target.x - position.x) / step, dy: (target.y - position.y) / step)
  }

  private func releasePointers(holding brick: SpillBrickNode) {
    for (id, pointer) in pointers where pointer.brick === brick {
      pointers[id] = nil
    }
  }

  /// The nearest brick within reach of a point. Fingers are wider than
  /// small bricks, so a touch just outside one still grabs it.
  private func nearestBrick(to point: CGPoint) -> SpillBrickNode? {
    var nearest: (brick: SpillBrickNode, distance: CGFloat)?
    for case let brick as SpillBrickNode in brickLayer.children where brick.physicsBody != nil {
      let distance = hypot(brick.position.x - point.x, brick.position.y - point.y)
      let reach = max(brick.sprite.size.width, brick.sprite.size.height) / 2 + SpillTuning.grabSlop
      if distance <= reach, distance < (nearest?.distance ?? .infinity) {
        nearest = (brick, distance)
      }
    }
    return nearest?.brick
  }

  #if os(iOS)
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches { pointerBegan(ObjectIdentifier(touch), at: touch.location(in: self), time: touch.timestamp) }
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches { pointerMoved(ObjectIdentifier(touch), to: touch.location(in: self), time: touch.timestamp) }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches { pointerEnded(ObjectIdentifier(touch), at: touch.location(in: self), time: touch.timestamp) }
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches { pointerEnded(ObjectIdentifier(touch), at: touch.location(in: self), time: touch.timestamp) }
  }
  #elseif os(macOS)
  override func mouseDown(with event: NSEvent) {
    pointerBegan(Self.mousePointer, at: event.location(in: self), time: event.timestamp)
  }

  override func mouseDragged(with event: NSEvent) {
    pointerMoved(Self.mousePointer, to: event.location(in: self), time: event.timestamp)
  }

  override func mouseUp(with event: NSEvent) {
    pointerEnded(Self.mousePointer, at: event.location(in: self), time: event.timestamp)
  }
  #endif
}

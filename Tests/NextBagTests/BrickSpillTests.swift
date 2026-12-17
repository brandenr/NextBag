import CoreGraphics
import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

struct SpillGravityTests {
  /// Gravity the device measures when it stands upright in each
  /// orientation, with the screen's bottom edge pointing at the floor.
  @Test(arguments: [
    (SpillScreenOrientation.portrait, DeviceGravity(x: 0, y: -1, z: 0)),
    (SpillScreenOrientation.portraitUpsideDown, DeviceGravity(x: 0, y: 1, z: 0)),
    (SpillScreenOrientation.landscapeLeft, DeviceGravity(x: 1, y: 0, z: 0)),
    (SpillScreenOrientation.landscapeRight, DeviceGravity(x: -1, y: 0, z: 0)),
  ])
  func uprightPullsTowardTheScreenBottom(orientation: SpillScreenOrientation, gravity: DeviceGravity) {
    let vector = SpillGravity.screenVector(gravity, orientation: orientation)
    #expect(abs(vector.dx) < 0.0001)
    #expect(abs(vector.dy + 1) < 0.0001)
    #expect(SpillGravity.tilt(vector) == 1)
  }

  @Test func tippingRightRollsBricksRight() {
    // Portrait, right edge lowered.
    let vector = SpillGravity.screenVector(DeviceGravity(x: 0.6, y: 0, z: -0.8), orientation: .portrait)
    #expect(vector.dx > 0.5)
    #expect(abs(vector.dy) < 0.0001)
  }

  @Test func tippingInLandscapeFollowsTheScreen() {
    // Turned clockwise (home edge left), the device's top edge is the
    // screen's right side. Raising it rolls bricks left.
    let vector = SpillGravity.screenVector(DeviceGravity(x: 0, y: -0.7, z: -0.7), orientation: .landscapeLeft)
    #expect(vector.dx < -0.6)
    // Lowering it rolls them right.
    let lowered = SpillGravity.screenVector(DeviceGravity(x: 0, y: 0.7, z: -0.7), orientation: .landscapeLeft)
    #expect(lowered.dx > 0.6)
  }

  @Test func lyingFlatHasNoPull() {
    let vector = SpillGravity.screenVector(DeviceGravity(x: 0, y: 0, z: -1), orientation: .portrait)
    #expect(vector == .zero)
    #expect(SpillGravity.tilt(vector) == 0)
  }

  @Test func dampingIsHighFlatAndLowUpright() {
    #expect(SpillGravity.linearDamping(tilt: 0) == SpillTuning.flatDamping)
    #expect(SpillGravity.linearDamping(tilt: 1) == SpillTuning.uprightDamping)
    #expect(SpillGravity.linearDamping(tilt: 2) == SpillTuning.uprightDamping)
    #expect(SpillGravity.linearDamping(tilt: 0.3) > SpillGravity.linearDamping(tilt: 0.7))
  }

  @Test(arguments: [
    (CGVector(dx: 0, dy: -1), SpillEdges.top),
    (CGVector(dx: 0, dy: 1), SpillEdges.bottom),
    (CGVector(dx: 1, dy: 0.2), SpillEdges.left),
    (CGVector(dx: -0.9, dy: -0.3), SpillEdges.right),
    (CGVector(dx: 0.1, dy: 0.1), SpillEdges.top),
  ])
  func bricksPourInOppositeGravity(gravity: CGVector, expected: SpillEdges) {
    #expect(SpillGravity.spawnEdge(for: gravity) == expected)
  }

  @Test(arguments: [SpillEdges.top, SpillEdges.bottom, SpillEdges.left, SpillEdges.right])
  func spawnPointsStayInside(edge: SpillEdges) {
    let bounds = CGRect(x: 0, y: 0, width: 390, height: 844)
    for fraction in [-1.0, 0, 0.5, 1, 2] as [CGFloat] {
      let point = SpillGravity.spawnPoint(edge: edge, fraction: fraction, in: bounds, inset: 20)
      #expect(bounds.insetBy(dx: 19, dy: 19).contains(point))
    }
  }

  @Test func spillsStopAtTheCap() {
    #expect(SpillGravity.bricksToAdd(current: 0, perSpill: 14, cap: 60) == 14)
    #expect(SpillGravity.bricksToAdd(current: 50, perSpill: 14, cap: 60) == 10)
    #expect(SpillGravity.bricksToAdd(current: 60, perSpill: 14, cap: 60) == 0)
    #expect(SpillGravity.bricksToAdd(current: 75, perSpill: 14, cap: 60) == 0)
  }

  @Test func dragSlowsBricksOverTime() {
    let start = CGVector(dx: 300, dy: -400)
    let oneSecond = SpillGravity.damped(start, rate: 1.6, step: 1)
    #expect(abs(hypot(oneSecond.dx, oneSecond.dy) - 500 * exp(-1.6)) < 0.001)
    #expect(SpillGravity.damped(start, rate: 0, step: 1) == start)
    // Sixty small steps slow it as much as one long one.
    var stepped = start
    for _ in 0..<60 { stepped = SpillGravity.damped(stepped, rate: 1.6, step: 1.0 / 60) }
    #expect(abs(stepped.dx - oneSecond.dx) < 0.001)
  }

  @Test func flickLeavesAtTheFingersSpeed() {
    let samples = [
      PointerSample(point: CGPoint(x: 0, y: 0), time: 10.00),
      PointerSample(point: CGPoint(x: 20, y: 10), time: 10.02),
      PointerSample(point: CGPoint(x: 80, y: 40), time: 10.08),
    ]
    let velocity = SpillGravity.releaseVelocity(samples: samples, releasedAt: 10.08)
    #expect(abs(velocity.dx - 1000) < 0.01)
    #expect(abs(velocity.dy - 500) < 0.01)
  }

  @Test func flickIgnoresOldMoves() {
    let samples = [
      PointerSample(point: CGPoint(x: -500, y: 0), time: 9.0),
      PointerSample(point: CGPoint(x: 0, y: 0), time: 10.0),
      PointerSample(point: CGPoint(x: 10, y: 0), time: 10.05),
    ]
    let velocity = SpillGravity.releaseVelocity(samples: samples, releasedAt: 10.05)
    #expect(abs(velocity.dx - 200) < 0.01)
  }

  @Test func brickSetDownGentlyStays() {
    let samples = [
      PointerSample(point: CGPoint(x: 0, y: 0), time: 10.0),
      PointerSample(point: CGPoint(x: 100, y: 0), time: 10.05),
    ]
    // The finger rested half a second before lifting.
    #expect(SpillGravity.releaseVelocity(samples: samples, releasedAt: 10.55) == .zero)
    #expect(SpillGravity.releaseVelocity(samples: [samples[0]], releasedAt: 10.0) == .zero)
    #expect(SpillGravity.releaseVelocity(samples: [], releasedAt: 10.0) == .zero)
  }

  @Test func flicksAreSpeedLimited() {
    let fast = SpillGravity.clamped(CGVector(dx: 3000, dy: 4000), to: 2500)
    #expect(abs(hypot(fast.dx, fast.dy) - 2500) < 0.001)
    #expect(abs(fast.dx / fast.dy - 0.75) < 0.0001)
    let slow = CGVector(dx: 10, dy: -20)
    #expect(SpillGravity.clamped(slow, to: 2500) == slow)
  }
}

struct SpillFieldTests {
  @Test func restingDropsBricksDown() {
    #expect(SpillField.resting.gravity(at: .zero) == CGVector(dx: 0, dy: -1))
  }

  @Test func tabletopStopsBricksOnTheFlatHalf() {
    let field = SpillField.tabletop(hingeY: 400)
    #expect(field.gravity(at: CGPoint(x: 100, y: 600)) == CGVector(dx: 0, dy: -1))
    #expect(field.gravity(at: CGPoint(x: 100, y: 200)) == .zero)
  }

  @Test func tiltUsesTheDeviceVector() {
    let vector = CGVector(dx: 0.3, dy: -0.5)
    #expect(SpillField.tilt(vector).gravity(at: CGPoint(x: 5, y: 5)) == vector)
  }
}

struct SpillEdgeGateTests {
  @Test func uprightOpensTheBottom() {
    var gate = SpillEdgeGate()
    #expect(gate.update(with: CGVector(dx: 0, dy: -1)) == .bottom)
  }

  @Test func flatKeepsEveryWall() {
    var gate = SpillEdgeGate()
    #expect(gate.update(with: CGVector(dx: 0.1, dy: -0.2)).isEmpty)
  }

  @Test func wallStaysOpenUntilTheDeviceLevelsOff() {
    var gate = SpillEdgeGate()
    gate.update(with: CGVector(dx: 0, dy: -0.6))
    #expect(gate.update(with: CGVector(dx: 0, dy: -0.45)) == .bottom)
    #expect(gate.update(with: CGVector(dx: 0, dy: -0.3)).isEmpty)
    // And doesn't reopen until the pull passes the open threshold again.
    #expect(gate.update(with: CGVector(dx: 0, dy: -0.5)).isEmpty)
  }

  @Test func diagonalOpensTwoWalls() {
    var gate = SpillEdgeGate()
    #expect(gate.update(with: CGVector(dx: 0.65, dy: -0.65)) == [.bottom, .right])
  }

  @Test func resetClosesEverything() {
    var gate = SpillEdgeGate()
    gate.update(with: CGVector(dx: -1, dy: 0))
    gate.reset()
    #expect(gate.open.isEmpty)
  }
}

struct SpillShapeTests {
  @Test func bricksPlatesAndTilesReadFromPartNames() {
    #expect(SpillShape.parse(partName: "Brick 1 x 4") == SpillShape(profile: .brick, studs: 4))
    #expect(SpillShape.parse(partName: "Plate 2 x 3") == SpillShape(profile: .plate, studs: 3))
    #expect(SpillShape.parse(partName: "Tile 1 x 2 with Groove") == SpillShape(profile: .tile, studs: 2))
    #expect(SpillShape.parse(partName: "Slope 45 2 x 1") == SpillShape(profile: .brick, studs: 2))
  }

  @Test func partsWithoutASizeAreLeftOut() {
    #expect(SpillShape.parse(partName: "Technic Pin with Friction Ridges") == nil)
    #expect(SpillShape.parse(partName: "Minifig Head") == nil)
    #expect(SpillShape.parse(partName: "Brick Round") == nil)
  }

  @Test func otherFamiliesAreLeftOutEvenWithASize() {
    #expect(SpillShape.parse(partName: "Tyre 14 x 6") == nil)
    #expect(SpillShape.parse(partName: "Wheel 11 x 6") == nil)
    #expect(SpillShape.parse(partName: "Wedge 2 x 3 Right") == SpillShape(profile: .brick, studs: 3))
  }

  @Test func longSidesRoundToADrawnLength() {
    #expect(SpillShape(profile: .brick, studs: 5).studs == 4 || SpillShape(profile: .brick, studs: 5).studs == 6)
    #expect(SpillShape(profile: .plate, studs: 16).studs == 6)
    #expect(SpillShape(profile: .plate, studs: 0).studs == 1)
  }

  @Test func tilesCollideWithTheirWholeHeight() {
    let tile = SpillShape(profile: .tile, studs: 2)
    #expect(!tile.hasStuds)
    #expect(tile.bodySize == tile.size)
    let brick = SpillShape(profile: .brick, studs: 2)
    #expect(brick.bodySize.height < brick.size.height)
  }
}

struct SpillColorTests {
  @Test func hexReadsWithOrWithoutAHash() {
    #expect(SpillColor(hex: "C91A09")?.rgb == 0xC91A09)
    #expect(SpillColor(hex: "#c91a09")?.rgb == 0xC91A09)
    #expect(SpillColor(hex: "C91A0") == nil)
    #expect(SpillColor(hex: "GGGGGG") == nil)
  }

  @Test func shadeIsDarkerOnEveryChannel() {
    #expect(SpillColor(rgb: 0xFFFFFF).shadeRGB == 0xB8B8B8)
    #expect(SpillColor(rgb: 0x000000).shadeRGB == 0)
  }
}

struct SpillPaletteTests {
  private func part(_ name: String, hex: String?, quantity: Int = 1, kind: CatalogPart.Kind = .brick, clear: Bool = false) -> CatalogPart {
    CatalogPart(partNumber: name, name: name, color: nil, quantity: quantity, kind: kind, colorHex: hex, isTransparent: clear)
  }

  @Test func usesTheSetsBricksWeightedByCount() throws {
    let palette = try #require(SpillPalette.from(parts: [
      part("Brick 2 x 4", hex: "C91A09", quantity: 6),
      part("Brick 4 x 2", hex: "C91A09", quantity: 2),
      part("Plate 1 x 2", hex: "05131D", quantity: 3),
      part("Tile 1 x 1", hex: "FCFCFC", clear: true),
    ]))
    #expect(palette.pieces.count == 3)
    #expect(palette.pieces.first == SpillPiece(shape: SpillShape(profile: .brick, studs: 4), color: SpillColor(rgb: 0xC91A09), weight: 8))
    #expect(palette.pieces.contains { $0.color.isTranslucent && $0.shape.profile == .tile })
  }

  @Test func leavesOutStickersFiguresAndUnsizedParts() {
    let palette = SpillPalette.from(parts: [
      part("Sticker Sheet for Set 6000", hex: "FFFFFF", kind: .sticker),
      part("Minifig Torso 1 x 1", hex: "FFFFFF", kind: .minifigure),
      part("Technic Pin", hex: "05131D"),
      part("Brick 1 x 2", hex: nil),
    ])
    #expect(palette == nil)
  }

  @Test func keepsAtMostFortyPieces() throws {
    let parts = (0..<60).map { part("Brick 1 x 2", hex: String(format: "%06lX", $0 * 1000)) }
    let palette = try #require(SpillPalette.from(parts: parts))
    #expect(palette.pieces.count == SpillPalette.maximumPieces)
  }

  @Test func fallbackLeansOnTheThemeColor() {
    let palette = SpillPalette.fallback(themeColor: .blue)
    let blue = palette.pieces.filter { $0.color.rgb == BrickColor.blue.rgb }.reduce(0) { $0 + $1.weight }
    let total = palette.pieces.reduce(0) { $0 + $1.weight }
    #expect(blue * 3 >= total * 2)
  }

  @Test func shakesSpillTheAppsBrightColors() {
    let colors = Set(SpillPalette.playful.pieces.map(\.color.rgb))
    #expect(colors == Set(BrickColor.playful.map(\.rgb)))
  }

  @Test func rollsPickPiecesByWeight() {
    let common = SpillPiece(shape: SpillShape(profile: .brick, studs: 2), color: SpillColor(rgb: 1), weight: 3)
    let rare = SpillPiece(shape: SpillShape(profile: .plate, studs: 2), color: SpillColor(rgb: 2), weight: 1)
    let palette = SpillPalette(pieces: [common, rare])
    #expect(palette.piece(at: 0) == common)
    #expect(palette.piece(at: 0.74) == common)
    #expect(palette.piece(at: 0.76) == rare)
    #expect(palette.piece(at: 1) == rare)
    #expect(SpillPalette(pieces: []).piece(at: 0.5) == nil)
  }
}

struct ShakeDetectorTests {
  /// Feeds alternating jolts and rests, a sample every 50 ms, and returns
  /// how many shakes were seen.
  private func shakes(_ detector: inout ShakeDetector, jolts: Int, every gap: Double, startingAt start: Double = 0, peak: Double = 2) -> Int {
    var count = 0
    for index in 0..<jolts {
      let time = start + Double(index) * gap
      if detector.add(magnitude: peak, at: time) { count += 1 }
      if detector.add(magnitude: 0.1, at: time + 0.05) { count += 1 }
    }
    return count
  }

  @Test func threeQuickJoltsMakeAShake() {
    var detector = ShakeDetector()
    #expect(shakes(&detector, jolts: 3, every: 0.2) == 1)
  }

  @Test func spreadOutJoltsDoNot() {
    var detector = ShakeDetector()
    #expect(shakes(&detector, jolts: 4, every: 0.6) == 0)
  }

  @Test func gentleMovementDoesNot() {
    var detector = ShakeDetector()
    #expect(shakes(&detector, jolts: 10, every: 0.1, peak: 1.0) == 0)
  }

  @Test func oneLongJoltCountsOnce() {
    var detector = ShakeDetector()
    var fired = false
    for step in 0..<20 {
      fired = fired || detector.add(magnitude: 2, at: Double(step) * 0.02)
    }
    #expect(!fired)
  }

  @Test func cooldownSeparatesShakes() {
    var detector = ShakeDetector()
    #expect(shakes(&detector, jolts: 3, every: 0.15) == 1)
    // Straight away: still cooling down.
    #expect(shakes(&detector, jolts: 3, every: 0.15, startingAt: 0.5) == 0)
    // Well after: counts again.
    #expect(shakes(&detector, jolts: 3, every: 0.15, startingAt: 3) == 1)
  }
}

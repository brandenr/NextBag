import CoreGraphics
import Testing
@testable import NextBag
@testable import NextBagKit

struct BrickProgressMathTests {
  @Test(arguments: [
    (0.0, 0), (0.003, 0), (0.05, 1), (0.1, 1), (0.35, 3), (0.99, 9), (0.996, 10), (1.0, 10), (1.5, 10),
    (-0.2, 0), (Double.nan, 0),
  ])
  func placedBricks(progress: Double, expected: Int) {
    #expect(BrickProgressMath.placedBricks(progress: progress, slots: 10) == expected)
  }

  @Test func noSlotsPlacesNothing() {
    #expect(BrickProgressMath.placedBricks(progress: 0.5, slots: 0) == 0)
  }

  @Test(arguments: [(0.0, 0), (0.354, 35), (0.356, 36), (1.0, 100), (2.0, 100), (-1.0, 0)])
  func percent(progress: Double, expected: Int) {
    #expect(BrickProgressMath.percent(progress) == expected)
  }

  @Test func addingSnapsUpToTheNextWholeBrick() {
    #expect(BrickProgressMath.addingBrick(to: 0, slots: 10) == 0.1)
    #expect(abs(BrickProgressMath.addingBrick(to: 0.35, slots: 10) - 0.4) < 1e-9)
    // 0.1 * 3 is stored as 0.30000000000000004; it still counts as 3 bricks.
    #expect(abs(BrickProgressMath.addingBrick(to: 0.1 * 3, slots: 10) - 0.4) < 1e-9)
    #expect(BrickProgressMath.addingBrick(to: 0.95, slots: 10) == 1)
    #expect(BrickProgressMath.addingBrick(to: 1, slots: 10) == 1)
  }

  @Test func removingSnapsDownToTheLastWholeBrick() {
    #expect(abs(BrickProgressMath.removingBrick(from: 0.35, slots: 10) - 0.3) < 1e-9)
    #expect(abs(BrickProgressMath.removingBrick(from: 0.4, slots: 10) - 0.3) < 1e-9)
    #expect(BrickProgressMath.removingBrick(from: 0.05, slots: 10) == 0)
    #expect(BrickProgressMath.removingBrick(from: 0, slots: 10) == 0)
  }
}

struct BrickColorTests {
  @Test func themeColorIgnoresCase() {
    #expect(BrickColor.forTheme("Star Wars") == BrickColor.forTheme("star wars"))
  }

  @Test func themeColorsComeFromThePlayfulSet() {
    for theme in ["Star Wars", "Minecraft", "City", "", "Ninjago"] {
      #expect(BrickColor.playful.contains(BrickColor.forTheme(theme)))
    }
  }

  @Test func rowsMatchTheirSectionHeader() {
    // Headers show `SetOrganizer.displayTheme`; rows pass the raw theme.
    #expect(BrickColor.forTheme("Star Wars ") == BrickColor.forTheme("Star Wars"))
    #expect(BrickColor.forTheme("") == BrickColor.forTheme(SetOrganizer.noTheme))
  }

  @Test func themeColorsVary() {
    let themes = ["Star Wars", "Minecraft", "City", "Ninjago", "Technic", "Ideas", "Disney", "Marvel Super Heroes"]
    #expect(Set(themes.map(BrickColor.forTheme)).count > 1)
  }
}

struct BrickGeometryTests {
  @Test func studCountFollowsWidthWhenNotGiven() {
    let studs = BrickGeometry.studRects(width: 140, top: 0, count: nil)
    #expect(studs.count == 5)
  }

  @Test func alwaysAtLeastOneStud() {
    #expect(BrickGeometry.studRects(width: 10, top: 0, count: nil).count == 1)
  }

  @Test func studsStayInsideTheBrick() {
    for stud in BrickGeometry.studRects(width: 84, top: 0, count: 3) {
      #expect(stud.minX >= 0)
      #expect(stud.maxX <= 84)
    }
  }

  @Test(arguments: [10.0, 30.0, 57.0, 95.0, 147.0, 260.0, 900.0])
  func fittedStudsStayInsideTheBrick(width: Double) {
    let studs = BrickGeometry.studRects(width: width, top: 0, count: nil)
    #expect(!studs.isEmpty)
    for stud in studs {
      #expect(stud.minX >= 0)
      #expect(stud.maxX <= width)
    }
  }

  /// A long theme name gets more studs at the same spacing, not two studs
  /// pushed to the ends.
  @Test func fittedStudsKeepOnePitchAndSize() {
    let narrow = BrickGeometry.studRects(width: 60, top: 0, count: nil)
    let wide = BrickGeometry.studRects(width: 260, top: 0, count: nil)
    #expect(wide.count > narrow.count)
    #expect(wide.count == 9)
    for row in [narrow, wide] {
      for (left, right) in zip(row, row.dropFirst()) {
        #expect(abs((right.midX - left.midX) - BrickMetrics.studPitch) < 0.001)
      }
    }
    #expect(Set((narrow + wide).map(\.width)).count == 1)
  }

  @Test func fittedStudsAreCentered() {
    let width: CGFloat = 147
    let studs = BrickGeometry.studRects(width: width, top: 0, count: nil)
    let left = studs.first!.minX
    let right = width - studs.last!.maxX
    #expect(abs(left - right) < 0.001)
  }

  @Test func narrowBrickGetsOneMiddleStud() {
    let studs = BrickGeometry.studRects(width: 20, top: 0, count: nil)
    #expect(studs.count == 1)
    #expect(abs(studs[0].midX - 10) < 0.001)
  }

  @Test func oddWidthsGiveNoStuds() {
    #expect(BrickGeometry.studRects(width: 0, top: 0, count: nil).isEmpty)
    #expect(BrickGeometry.studRects(width: .infinity, top: 0, count: nil).isEmpty)
    #expect(BrickGeometry.fittedStudCount(width: .greatestFiniteMagnitude) == 10_000)
    #expect(BrickGeometry.fittedStudCount(width: -.greatestFiniteMagnitude) == 1)
  }
}

import CoreGraphics
import Testing
@testable import NextBag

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
}

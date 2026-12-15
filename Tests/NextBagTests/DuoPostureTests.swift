import CoreGraphics
import Testing
@testable import NextBag

struct DuoPostureTests {
  private let portrait = CGSize(width: 400, height: 860)
  private let landscape = CGSize(width: 860, height: 400)
  private let verticalFold = CGRect(x: 390, y: 0, width: 20, height: 860)
  private let horizontalFold = CGRect(x: 0, y: 420, width: 860, height: 20)

  @Test func withoutAHingeItIsStandard() {
    #expect(DuoPosture.resolve(hinge: .unavailable, activeFolds: [], windowSize: portrait) == .standard)
  }

  @Test func closedUprightIsTheCover() {
    #expect(DuoPosture.resolve(hinge: .closed, activeFolds: [], windowSize: portrait) == .cover)
  }

  @Test func closedInLandscapeIsTented() {
    #expect(DuoPosture.resolve(hinge: .closed, activeFolds: [], windowSize: landscape) == .tented)
  }

  @Test func verticalFoldIsABook() {
    let posture = DuoPosture.resolve(hinge: .partiallyOpen, activeFolds: [verticalFold], windowSize: CGSize(width: 800, height: 860))
    #expect(posture == .book(hinge: verticalFold))
  }

  @Test func horizontalFoldIsTabletop() {
    let posture = DuoPosture.resolve(hinge: .partiallyOpen, activeFolds: [horizontalFold], windowSize: CGSize(width: 860, height: 860))
    #expect(posture == .tabletop(hinge: horizontalFold))
  }

  @Test func activeFoldWinsWhenTheStatusIsMissing() {
    let posture = DuoPosture.resolve(hinge: .unavailable, activeFolds: [verticalFold], windowSize: CGSize(width: 800, height: 860))
    #expect(posture == .book(hinge: verticalFold))
  }

  @Test func fullyOpenIsFlatEvenWithAFoldReported() {
    #expect(DuoPosture.resolve(hinge: .fullyOpen, activeFolds: [verticalFold], windowSize: portrait) == .flat)
  }

  @Test func partOpenWithoutAFoldIsFlat() {
    #expect(DuoPosture.resolve(hinge: .partiallyOpen, activeFolds: [], windowSize: portrait) == .flat)
  }
}

struct DuoPanesTests {
  @Test func bookPagesSitEachSideOfTheHinge() {
    let hinge = CGRect(x: 390, y: 0, width: 20, height: 860)
    let panes = DuoPanes(posture: .book(hinge: hinge), size: CGSize(width: 800, height: 860))
    #expect(panes.primary == CGRect(x: 0, y: 0, width: 390, height: 860))
    #expect(panes.secondary == CGRect(x: 410, y: 0, width: 390, height: 860))
  }

  @Test func tabletopHalvesSitAboveAndBelowTheHinge() {
    let hinge = CGRect(x: 0, y: 420, width: 860, height: 20)
    let panes = DuoPanes(posture: .tabletop(hinge: hinge), size: CGSize(width: 860, height: 860))
    #expect(panes.primary == CGRect(x: 0, y: 0, width: 860, height: 420))
    #expect(panes.secondary == CGRect(x: 0, y: 440, width: 860, height: 420))
  }

  @Test func aHingeTooNearTheEdgeGivesOnePane() {
    let hinge = CGRect(x: 100, y: 0, width: 20, height: 860)
    let panes = DuoPanes(posture: .book(hinge: hinge), size: CGSize(width: 400, height: 860))
    #expect(panes.secondary == nil)
    // The single pane stays on the roomier side, clear of the hinge.
    #expect(panes.primary == CGRect(x: 120, y: 0, width: 280, height: 860))
  }

  @Test func aLowTabletopHingeKeepsContentAboveIt() {
    let hinge = CGRect(x: 0, y: 760, width: 860, height: 20)
    let panes = DuoPanes(posture: .tabletop(hinge: hinge), size: CGSize(width: 860, height: 860))
    #expect(panes.secondary == nil)
    #expect(panes.primary == CGRect(x: 0, y: 0, width: 860, height: 760))
  }

  @Test func coverAndTentedUseTheWholeScreen() {
    let size = CGSize(width: 400, height: 860)
    #expect(DuoPanes(posture: .cover, size: size).secondary == nil)
    #expect(DuoPanes(posture: .tented, size: size).primary == CGRect(origin: .zero, size: size))
  }

  @Test func wideFlatScreensSplitAndNarrowOnesDoNot() {
    #expect(DuoPanes(posture: .flat, size: CGSize(width: 800, height: 860)).secondary != nil)
    #expect(DuoPanes(posture: .standard, size: CGSize(width: 400, height: 860)).secondary == nil)
  }
}

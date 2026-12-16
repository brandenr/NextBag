import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

struct SetKindTests {
  @Test func newSetsAreProjects() {
    #expect(LegoSet(setNumber: "21324", name: "123 Sesame Street", theme: "Ideas").kind == .project)
  }

  @Test func switchingKindsKeepsTheRebuildProgress() {
    let set = LegoSet(setNumber: "76994", name: "Green Hill Zone", theme: "Sonic the Hedgehog", buildProgress: 0.4)

    set.kind = .built
    #expect(set.kindRawValue == "built")
    #expect(set.buildProgress == 0.4)

    set.kind = .project
    #expect(set.buildProgress == 0.4)
  }

  @Test func unknownStoredTextReadsAsAProject() {
    #expect(SetKind(storedValue: "forParts") == .project)
    #expect(SetKind(storedValue: "built") == .built)
  }

  @Test func filterTitlesAndMatches() {
    #expect(SetKindFilter.project.title == "Project Sets")
    #expect(SetKindFilter.built.title == "Built Sets")
    #expect(SetKindFilter.all.includes(.built))
    #expect(!SetKindFilter.project.includes(.built))
    #expect(SetKindFilter.built.includes(.built))
  }
}

struct BagProgressTests {
  @Test func newBuildsTrackBagsAndBuiltSetsTrackNothing() {
    #expect(SetKind.project.tracksProgress && !SetKind.project.tracksBags)
    #expect(SetKind.newBuild.tracksProgress && SetKind.newBuild.tracksBags)
    #expect(!SetKind.built.tracksProgress && !SetKind.built.tracksBags)
    #expect(SetKind(storedValue: "newBuild") == .newBuild)
    #expect(SetKindFilter.newBuild.title == "New Builds")
    #expect(SetKindFilter.newBuild.includes(.newBuild))
    #expect(!SetKindFilter.project.includes(.newBuild))
  }

  @Test func finishingBagsMovesProgress() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", kind: .newBuild)
    set.setBagCount(8)
    #expect(set.tracksBags)
    let now = Date(timeIntervalSince1970: 1_000)
    set.setBagsDone(3, now: now)
    #expect(set.bagsDone == 3)
    #expect(set.buildProgress == 3.0 / 8.0)
    #expect(set.lastWorkedOn == now)
    set.setBagsDone(20)
    #expect(set.bagsDone == 8)
    #expect(set.buildProgress == 1)
    set.setBagsDone(-2)
    #expect(set.bagsDone == 0)
  }

  @Test func changingTheBagCountKeepsWholeBags() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", buildProgress: 0.3, kind: .newBuild)
    set.setBagCount(10)
    #expect(set.bagsDone == 3)
    #expect(set.lastWorkedOn == nil)
    set.setBagCount(4)
    #expect(set.bagsDone == 1)
    #expect(set.buildProgress == 0.25)
    set.setBagCount(0)
    #expect(set.bagsDone == 0)
    #expect(!set.tracksBags)
  }

  @Test func aLeftoverBagCountLeavesAProjectAlone() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", buildProgress: 0.45)
    let original = SetDetailsDraft(set)
    var draft = original
    // Typed while New Build was picked, then switched back to a project.
    draft.bagCount = 8
    draft.apply(to: set, changedFrom: original)
    #expect(set.bagCount == 0)
    #expect(set.buildProgress == 0.45)

    draft.kind = .newBuild
    draft.apply(to: set, changedFrom: original)
    #expect(set.bagCount == 8)
    #expect(set.bagsDone == 3)
  }

  @Test func switchingBackToANewBuildBringsBagsInStep() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", kind: .newBuild)
    set.setBagCount(8)
    set.setBagsDone(2)

    // Made a project, moved to 75% there, then made a new build again.
    var draft = SetDetailsDraft(set)
    draft.kind = .project
    draft.apply(to: set, changedFrom: SetDetailsDraft(set))
    set.buildProgress = 0.75
    let original = SetDetailsDraft(set)
    draft = original
    draft.kind = .newBuild
    draft.apply(to: set, changedFrom: original)

    #expect(set.bagCount == 8)
    #expect(set.bagsDone == 6)
    #expect(set.buildProgress == 0.75)
  }

  @Test func changingTheSetNumberForgetsItsInstructions() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars")
    set.instructionsRaw = "saved"
    set.instructionsCheckedAt = Date(timeIntervalSince1970: 1_000)

    let original = SetDetailsDraft(set)
    var draft = original
    draft.name = "Mandalorian Starfighter (2021)"
    draft.apply(to: set, changedFrom: original)
    #expect(set.instructionsRaw == "saved")

    draft.setNumber = "75325"
    draft.apply(to: set, changedFrom: original)
    #expect(set.setNumber == "75325")
    #expect(set.instructionsRaw.isEmpty)
    #expect(set.instructionsCheckedAt == nil)
  }

  @Test func withoutABagCountBagsDoNothing() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", kind: .newBuild)
    set.setBagsDone(2)
    #expect(set.bagsDone == 0)
    #expect(set.buildProgress == 0)
  }
}

struct MissingPartsTests {
  @Test func roundTripsThroughText() {
    var parts = MissingParts()
    parts.setCount(2, for: .init(partNumber: "3001", color: "Red"))
    parts.setCount(1, for: .init(partNumber: "3023", color: "Light\tGray"))
    let decoded = MissingParts(encoded: parts.encoded)
    #expect(decoded == parts)
    #expect(decoded.totalPieces == 3)
    parts.setCount(0, for: .init(partNumber: "3001", color: "Red"))
    #expect(parts.count(for: .init(partNumber: "3001", color: "Red")) == 0)
    #expect(parts.totalPieces == 1)
  }

  @Test func ignoresBrokenLines() {
    let parts = MissingParts(encoded: "3001\tRed\t2\nnonsense\n3002\tBlue\tx")
    #expect(parts.totalPieces == 2)
  }
}

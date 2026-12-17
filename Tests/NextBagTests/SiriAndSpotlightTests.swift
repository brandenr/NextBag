import CoreSpotlight
import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagIntents
@testable import NextBagKit

struct SetProgressSummaryTests {
  @Test func statusTitleFollowsTheKind() {
    #expect(SetProgressSummary(name: "Castle", kind: .built, progress: 0.4).statusTitle == "Still built")
    #expect(SetProgressSummary(name: "Castle", kind: .project, progress: 0.4).statusTitle == "In progress")
    #expect(SetProgressSummary(name: "Castle", kind: .newBuild, progress: 0.25, bagsDone: 2, bagCount: 8).statusTitle == "Bag 3 of 8")
    #expect(SetProgressSummary(name: "Castle", kind: .newBuild, progress: 1, bagsDone: 8, bagCount: 8).statusTitle == "All bags built")
    // A new build without counted bags reads like a rebuild.
    #expect(SetProgressSummary(name: "Castle", kind: .newBuild, progress: 0).statusTitle == "Not started")
  }

  @Test func spokenProgressIsOneSentence() {
    #expect(SetProgressSummary(name: "Castle", kind: .project, progress: 0.42).spokenProgress == "It's 42% rebuilt.")
    #expect(SetProgressSummary(name: "Castle", kind: .project, progress: 1).spokenProgress == "It's fully rebuilt.")
    #expect(SetProgressSummary(name: "Castle", kind: .project, progress: 0).spokenProgress == "It hasn't been started.")
    #expect(SetProgressSummary(name: "Castle", kind: .built, progress: 0).spokenProgress == "It's still built.")
    #expect(SetProgressSummary(name: "Castle", kind: .newBuild, progress: 0.25, bagsDone: 2, bagCount: 8).spokenProgress == "Next up is bag 3 of 8.")
    #expect(SetProgressSummary(name: "Castle", kind: .newBuild, progress: 1, bagsDone: 8, bagCount: 8).spokenProgress == "All 8 bags are built.")
  }

  @Test func theCurrentBuildIsTheOneWorkedOnLast() {
    let now = Date.now
    let sets = [
      SetProgressSummary(name: "Castle", kind: .project, progress: 0.5, lastWorkedOn: now - 3600),
      SetProgressSummary(name: "Falcon", kind: .newBuild, progress: 0.25, bagsDone: 2, bagCount: 8, lastWorkedOn: now),
      SetProgressSummary(name: "Ship", kind: .project, progress: 1, lastWorkedOn: now + 60),
      SetProgressSummary(name: "Boat", kind: .built, progress: 0.5, lastWorkedOn: now + 60),
    ]
    #expect(SetProgressSummary.currentBuildAnswer(sets) == "You're building Falcon. Next up is bag 3 of 8. 1 more set is under way.")
  }

  @Test func withNothingUnderWayItCountsWhatsWaiting() {
    let waiting = [
      SetProgressSummary(name: "Castle", kind: .project, progress: 0),
      SetProgressSummary(name: "Ship", kind: .project, progress: 1),
    ]
    #expect(SetProgressSummary.currentBuildAnswer(waiting) == "Nothing's under way right now. 1 set is waiting to be started.")
    #expect(SetProgressSummary.currentBuildAnswer([]) == "Nothing's under way right now.")
  }

  @Test func percentMatchesTheProgressBar() {
    #expect(BuildStatus.percent(0.426) == 43)
    #expect(BuildStatus.percent(1.4) == 100)
    #expect(BuildStatus.percent(.nan) == 0)
  }
}

struct AddBagTests {
  @Test func addsTheNextBagUntilAllAreBuilt() {
    let set = LegoSet(setNumber: "75192", name: "Falcon", theme: "Star Wars", kind: .newBuild)
    set.setBagCount(2)
    #expect(set.addNextBag() == .added(done: 1, count: 2))
    #expect(set.buildProgress == 0.5)
    #expect(set.addNextBag() == .added(done: 2, count: 2))
    #expect(set.addNextBag() == .allBuilt(count: 2))
    #expect(set.bagsDone == 2)
  }

  @Test func aSetWithoutBagsIsLeftAlone() {
    let set = LegoSet(setNumber: "6080", name: "King's Castle", theme: "Castle", buildProgress: 0.3)
    #expect(set.addNextBag() == .notTrackingBags)
    #expect(set.buildProgress == 0.3)
  }

  @Test func siriSaysWhatHappened() {
    #expect(AddBagOutcome.added(done: 3, count: 8).answer(setName: "Falcon") == "Bag 3 of 8 is built on Falcon.")
    #expect(AddBagOutcome.added(done: 8, count: 8).answer(setName: "Falcon") == "That was the last bag. Falcon is built!")
    #expect(AddBagOutcome.allBuilt(count: 8).answer(setName: "Falcon") == "All 8 bags of Falcon are built already.")
    #expect(AddBagOutcome.notTrackingBags.answer(setName: "Castle") == "Castle isn't tracked bag by bag. You can update its progress in Next Bag.")
  }
}

struct SetEntityTests {
  private func makeContainer() throws -> ModelContainer {
    let schema = NextBagStore.schema
    return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  @Test func anEntityFindsItsSetUntilTheSetIsDeleted() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    context.insert(set)
    try context.save()

    let entity = try #require(SetEntity(set))
    #expect(SetEntityID.persistentID(from: entity.id) == set.persistentModelID)
    #expect(try SetEntityQuery.set(withID: entity.id, in: context) === set)
    #expect(try SetEntityQuery.set(withID: "not-a-set", in: context) == nil)

    context.delete(set)
    try context.save()
    #expect(try SetEntityQuery.set(withID: entity.id, in: context) == nil)
  }

  @Test func anEntityDescribesTheSetForSpotlight() throws {
    let container = try makeContainer()
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad", buildProgress: 0.5)
    container.mainContext.insert(set)
    try container.mainContext.save()

    let entity = try #require(SetEntity(set))
    #expect(entity.name == "Hive Crawler")
    #expect(entity.status == "In progress")
    let attributes = entity.attributeSet
    #expect(attributes.displayName == "Hive Crawler")
    #expect(attributes.keywords?.contains("70708") == true)
    #expect(attributes.keywords?.contains("Galaxy Squad") == true)
  }

  @Test func theNavigatorHoldsARequestUntilAWindowShowsIt() throws {
    let container = try makeContainer()
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    container.mainContext.insert(set)
    try container.mainContext.save()

    let navigator = SetNavigator()
    navigator.open(set.persistentModelID)
    #expect(navigator.requestedSet == set.persistentModelID)
    navigator.clearRequest()
    #expect(navigator.requestedSet == nil)
  }
}

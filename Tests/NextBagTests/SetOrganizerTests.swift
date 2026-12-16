import Testing
import Foundation
@testable import NextBag
@testable import NextBagKit

private nonisolated struct Item: SetSortable, Equatable {
  var setNumber: String
  var name: String
  var theme: String
  var buildProgress: Double = 0
  var kind: SetKind = .project
  var dateAdded: Date = .distantPast
  var lastWorkedOn: Date?
  var storageSpot: String = ""
}

struct SetOrganizerTests {
  @Test func groupsByThemeAlphabetically() {
    let items = [
      Item(setNumber: "21129", name: "The Mushroom Island", theme: "Minecraft"),
      Item(setNumber: "", name: "Mystery set", theme: "  "),
      Item(setNumber: "21126", name: "The Wither", theme: "Minecraft"),
      Item(setNumber: "60117", name: "Van and Caravan", theme: "City"),
    ]

    let sections = SetOrganizer.sections(for: items, order: .theme)

    #expect(sections.map(\.title) == ["City", "Minecraft", "No theme"])
    #expect(sections[1].items.map(\.name) == ["The Mushroom Island", "The Wither"])
  }

  @Test func groupsByProgressWithInProgressFirst() {
    let items = [
      Item(setNumber: "1", name: "Done", theme: "A", buildProgress: 1),
      Item(setNumber: "2", name: "Half", theme: "A", buildProgress: 0.5),
      Item(setNumber: "3", name: "Untouched", theme: "A", buildProgress: 0),
      Item(setNumber: "4", name: "Most", theme: "A", buildProgress: 0.9),
    ]

    let sections = SetOrganizer.sections(for: items, order: .progress)

    #expect(sections.map(\.title) == ["In progress", "Not started", "Rebuilt"])
    #expect(sections[0].items.map(\.name) == ["Most", "Half"])
  }

  @Test func ordersSetNumbersNumericallyWithUnknownLast() {
    let items = [
      Item(setNumber: "", name: "Blacktron set", theme: "Blacktron"),
      Item(setNumber: "70900", name: "Balloon Escape", theme: "Batman"),
      Item(setNumber: "6038", name: "Wolfpack Renegades", theme: "System"),
    ]

    let sections = SetOrganizer.sections(for: items, order: .setNumber)

    #expect(sections.count == 1)
    #expect(sections[0].items.map(\.setNumber) == ["6038", "70900", ""])
  }

  @Test func emptyListHasNoSections() {
    #expect(SetOrganizer.sections(for: [Item](), order: .name).isEmpty)
  }

  @Test(arguments: ["wither", "21126", "minecraft", ""])
  func searchMatchesNameNumberOrTheme(query: String) {
    let item = Item(setNumber: "21126", name: "The Wither", theme: "Minecraft")
    #expect(SetOrganizer.matches(item, query: query))
  }

  @Test func focusPrefersTheFirstCandidateStillPresent() {
    let sets = ["Half built", "Boxed", "Rebuilt"]
    #expect(SetOrganizer.focus(preferring: "Boxed", "Rebuilt", in: sets) == "Boxed")
    #expect(SetOrganizer.focus(preferring: nil, "Rebuilt", in: sets) == "Rebuilt")
  }

  @Test func focusSkipsADeletedCandidate() {
    #expect(SetOrganizer.focus(preferring: "Deleted", "Boxed", in: ["Half built", "Boxed"]) == "Boxed")
  }

  @Test func focusFallsBackToTheFirstRebuild() {
    #expect(SetOrganizer.focus(preferring: String?.none, nil, in: ["Half built", "Boxed"]) == "Half built")
    #expect(SetOrganizer.focus(preferring: "Boxed", in: [String]()) == nil)
  }

  @Test func searchRejectsUnrelatedText() {
    let item = Item(setNumber: "21126", name: "The Wither", theme: "Minecraft")
    #expect(!SetOrganizer.matches(item, query: "Batman"))
  }

  @Test func countsSetsByStatus() {
    let items = [
      Item(setNumber: "1", name: "Done", theme: "A", buildProgress: 1),
      Item(setNumber: "2", name: "Half", theme: "A", buildProgress: 0.5),
      Item(setNumber: "3", name: "Started", theme: "A", buildProgress: 0.1),
      Item(setNumber: "4", name: "Boxed", theme: "A"),
    ]
    #expect(SetOrganizer.count(items, status: .complete) == 1)
    #expect(SetOrganizer.count(items, status: .inProgress) == 2)
    #expect(SetOrganizer.count(items, status: .notStarted) == 1)
  }

  @Test func builtSetsSortAfterTheRebuildsAndIgnoreSavedProgress() {
    let items = [
      Item(setNumber: "1", name: "Done", theme: "A", buildProgress: 1),
      Item(setNumber: "2", name: "Sonic Mania", theme: "B", buildProgress: 0.4, kind: .built),
      Item(setNumber: "3", name: "Half", theme: "A", buildProgress: 0.5),
      Item(setNumber: "4", name: "Green Hill", theme: "B", kind: .built),
    ]

    let sections = SetOrganizer.sections(for: items, order: .progress)

    #expect(sections.map(\.title) == ["In progress", "Rebuilt", "Still built"])
    #expect(sections[2].items.map(\.name) == ["Green Hill", "Sonic Mania"])
  }

  @Test func onlyBuiltSetsMakeNoStillBuiltSection() {
    let items = [Item(setNumber: "1", name: "Half", theme: "A", buildProgress: 0.5)]
    #expect(SetOrganizer.sections(for: items, order: .progress).map(\.title) == ["In progress"])
  }

  @Test func rebuildCountsSkipBuiltSets() {
    let items = [
      Item(setNumber: "1", name: "Done", theme: "A", buildProgress: 1),
      Item(setNumber: "2", name: "Kept built", theme: "A", buildProgress: 1, kind: .built),
      Item(setNumber: "3", name: "Boxed", theme: "A"),
      Item(setNumber: "4", name: "Also built", theme: "A", kind: .built),
    ]

    #expect(SetOrganizer.count(items, status: .complete) == 1)
    #expect(SetOrganizer.count(items, status: .notStarted) == 1)
    #expect(SetOrganizer.count(items, kind: .built) == 2)
    #expect(SetOrganizer.stage(of: items[1]) == nil)
    #expect(CollectionCounts(items) == CollectionCounts(rebuilt: 1, notStarted: 1, stillBuilt: 2))
    #expect(CollectionCounts(items).projects == 2)
  }

  @Test func collectionSummaries() {
    let counts = CollectionCounts(rebuilt: 12, inProgress: 3, notStarted: 2, stillBuilt: 8)
    #expect(counts.rebuildSummary == "12 rebuilt, 3 in progress")
    #expect(counts.builtSummary == "8 still built")
    #expect(CollectionCounts(rebuilt: 1).builtSummary == nil)
    #expect(CollectionCounts(newBuilds: 2).newBuildSummary == "2 new builds")
    #expect(CollectionCounts(rebuilt: 1).newBuildSummary == nil)
  }

  @Test func newBuildsAreCountedOnTheirOwnLine() {
    let items = [
      Item(setNumber: "1", name: "Rebuilding", theme: "A", buildProgress: 0.5),
      Item(setNumber: "2", name: "Fresh box", theme: "A", buildProgress: 0.5, kind: .newBuild),
    ]
    let counts = CollectionCounts(items)

    #expect(counts == CollectionCounts(inProgress: 1, newBuilds: 1))
    // The rebuild line opens the Project Sets filter, so it must count only those.
    #expect(counts.projects == SetOrganizer.filter(items, by: .project).count)
    #expect(counts.newBuilds == SetOrganizer.filter(items, by: .newBuild).count)
  }

  @Test func filterKeepsOneKindOrAll() {
    let items = [
      Item(setNumber: "1", name: "Project", theme: "A"),
      Item(setNumber: "2", name: "Built", theme: "A", kind: .built),
    ]

    #expect(SetOrganizer.filter(items, by: .all) == items)
    #expect(SetOrganizer.filter(items, by: .project).map(\.name) == ["Project"])
    #expect(SetOrganizer.filter(items, by: .built).map(\.name) == ["Built"])
  }

  @Test func buildStatusThresholds() {
    #expect(BuildStatus(progress: 0) == .notStarted)
    #expect(BuildStatus(progress: 0.05) == .inProgress)
    #expect(BuildStatus(progress: 1) == .complete)
  }
}

private struct Copy: SeedMergeCandidate, Equatable {
  let id: Int
  var buildProgress: Double = 0
  var photoCount: Int = 0
  var dateAdded: Date = .distantPast
}

struct SeedMergeTests {
  @Test func keepsTheCopyWithTheMostProgress() {
    let copies = [Copy(id: 1, buildProgress: 0.2, photoCount: 5), Copy(id: 2, buildProgress: 0.6)]
    #expect(SeedImporter.preferredCopy(in: copies)?.id == 2)
  }

  @Test func breaksProgressTiesByPhotosThenAge() {
    let older = Date(timeIntervalSince1970: 0)
    let newer = Date(timeIntervalSince1970: 100)
    #expect(SeedImporter.preferredCopy(in: [Copy(id: 1), Copy(id: 2, photoCount: 1)])?.id == 2)
    #expect(SeedImporter.preferredCopy(in: [Copy(id: 1, dateAdded: newer), Copy(id: 2, dateAdded: older)])?.id == 2)
  }

  @Test func recentlyWorkedOnPutsTheLatestFirst() {
    let items = [
      Item(setNumber: "1", name: "Untouched", theme: "City", dateAdded: Date(timeIntervalSince1970: 50)),
      Item(setNumber: "2", name: "Yesterday", theme: "City", lastWorkedOn: Date(timeIntervalSince1970: 200)),
      Item(setNumber: "3", name: "Today", theme: "City", lastWorkedOn: Date(timeIntervalSince1970: 300)),
    ]
    let sections = SetOrganizer.sections(for: items, order: .recentlyWorkedOn)
    #expect(sections.count == 1)
    #expect(sections.first?.items.map(\.name) == ["Today", "Yesterday", "Untouched"])
  }

  @Test func searchFindsTheStorageSpot() {
    let item = Item(setNumber: "6038", name: "Wolfpack Renegades", theme: "Castle", storageSpot: "Blue bin 3")
    #expect(SetOrganizer.matches(item, query: "blue bin"))
  }
}

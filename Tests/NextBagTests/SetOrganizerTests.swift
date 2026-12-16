import Testing
import Foundation
@testable import NextBag

private struct Item: SetSortable, Equatable {
  var setNumber: String
  var name: String
  var theme: String
  var buildProgress: Double = 0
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

  @Test func buildStatusThresholds() {
    #expect(BuildStatus(progress: 0) == .notStarted)
    #expect(BuildStatus(progress: 0.05) == .inProgress)
    #expect(BuildStatus(progress: 1) == .complete)
  }
}

struct OwnedSetSeedTests {
  @Test func containsEveryListedSet() {
    #expect(OwnedSetSeed.sets.count == 90)
  }

  @Test func setNumbersAreUnique() {
    let numbers = OwnedSetSeed.sets.map(\.number).filter { !$0.isEmpty }
    #expect(Set(numbers).count == numbers.count)
  }

  @Test func everySetHasANameAndTheme() {
    #expect(OwnedSetSeed.sets.allSatisfy { !$0.name.isEmpty && !$0.theme.isEmpty })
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

  @Test func seedKeysAreUnique() {
    let keys = OwnedSetSeed.sets.map(SeedImporter.key(for:))
    #expect(Set(keys).count == keys.count)
  }
}

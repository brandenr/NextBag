import Testing
@testable import BrickRebuild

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

  @Test func searchRejectsUnrelatedText() {
    let item = Item(setNumber: "21126", name: "The Wither", theme: "Minecraft")
    #expect(!SetOrganizer.matches(item, query: "Batman"))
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

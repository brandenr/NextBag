import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

private final nonisolated class EditableSet: SetDetailsEditable {
  var setNumber: String
  var name: String
  var theme: String
  var pieceCount: Int?
  var kind: SetKind

  init(setNumber: String = "", name: String = "", theme: String = "", pieceCount: Int? = nil, kind: SetKind = .project) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.pieceCount = pieceCount
    self.kind = kind
  }
}

/// Counts writes to `kind`, to check what restoring touches.
private final nonisolated class CountingSet: SetDetailsEditable {
  var setNumber = ""
  var name = "Green Hill"
  var theme = ""
  var pieceCount: Int?
  var kind: SetKind = .project {
    didSet { kindWrites += 1 }
  }
  var kindWrites = 0
}

struct SetDetailsDraftTests {
  @Test func restoringLeavesAnUnchangedKindUnwritten() {
    // A kind this build doesn't know reads as a project; restoring must not
    // write "project" over it.
    let set = CountingSet()
    let before = SetDetailsDraft(set)
    var draft = before
    draft.name = "Green Hill Zone"
    draft.apply(to: set, changedFrom: before)

    before.restore(set)

    #expect(set.kindWrites == 0)
    #expect(set.name == "Green Hill")
  }

  @Test func carriesTheKind() {
    let set = EditableSet(name: "Sonic's Speed Sphere Challenge", kind: .built)
    var draft = SetDetailsDraft(set)
    #expect(draft.kind == .built)

    draft.kind = .project
    #expect(draft.cleaned.kind == .project)
    draft.apply(to: set, changedFrom: SetDetailsDraft(set))
    #expect(set.kind == .project)
  }

  @Test func anUntouchedKindIsLeftAlone() {
    let set = EditableSet(name: "Green Hill")
    let original = SetDetailsDraft(set)
    var draft = original
    draft.name = "Green Hill Zone"
    // Meanwhile another device marks it as still built.
    set.kind = .built

    draft.apply(to: set, changedFrom: original)

    #expect(set.kind == .built)
  }

  @Test func restoringPutsTheKindBack() {
    let set = EditableSet(name: "Green Hill", kind: .built)
    let before = SetDetailsDraft(set)
    var draft = before
    draft.kind = .project
    draft.apply(to: set, changedFrom: before)

    before.restore(set)

    #expect(set.kind == .built)
  }

  @Test func aCatalogDraftKeepsTheKindItIsGiven() {
    let found = CatalogSet(setNumber: "76994-1", name: "Sonic's Green Hill Zone Loop Challenge", theme: "Sonic the Hedgehog", pieceCount: 802)
    #expect(SetDetailsDraft(found).kind == .project)
    #expect(SetDetailsDraft(found, kind: .built).kind == .built)
  }

  @Test func startsFromTheSet() {
    let set = EditableSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad", pieceCount: 412)
    #expect(SetDetailsDraft(set) == SetDetailsDraft(name: "Hive Crawler", setNumber: "70708", theme: "Galaxy Squad", pieceCount: 412))
  }

  @Test func savingCleansAndWritesEveryField() {
    let set = EditableSet(name: "Anna's Canoe Expedition", theme: "Disney")
    var draft = SetDetailsDraft(set)
    draft.setNumber = " 41165-1 "
    draft.name = "  Anna's Canoe Expedition\n"
    draft.theme = " Disney Princess "
    draft.pieceCount = 108

    draft.apply(to: set)

    #expect(set.setNumber == "41165")
    #expect(set.name == "Anna's Canoe Expedition")
    #expect(set.theme == "Disney Princess")
    #expect(set.pieceCount == 108)
  }

  @Test func anEditThatOnlyCleansAValueIsSaved() {
    let set = EditableSet(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars")
    let original = SetDetailsDraft(set)
    var draft = original
    draft.setNumber = "75316"

    draft.apply(to: set, changedFrom: original)

    #expect(set.setNumber == "75316")
  }

  @Test func restoringPutsTheSetBackExactly() {
    let set = EditableSet(setNumber: "70708", name: " Hive Crawler", theme: "Galaxy Squad", pieceCount: 412)
    let before = SetDetailsDraft(set)
    var draft = before
    draft.name = "Bug Obliterator"
    draft.pieceCount = nil
    draft.apply(to: set, changedFrom: before)

    before.restore(set)

    #expect(SetDetailsDraft(set) == before)
  }

  @Test func savingAnEditLeavesUntouchedFieldsAlone() {
    let set = EditableSet(setNumber: "", name: "Blacktron set", theme: "Space")
    let original = SetDetailsDraft(set)
    var draft = original
    draft.setNumber = "6876"
    // Meanwhile another device renames the set and changes its theme.
    set.name = "Alienator"
    set.theme = "Blacktron"

    draft.apply(to: set, changedFrom: original)

    #expect(set.setNumber == "6876")
    #expect(set.name == "Alienator")
    #expect(set.theme == "Blacktron")
  }

  @Test func needsANameToSave() {
    #expect(!SetDetailsDraft(name: "   ", setNumber: "6038").canSave)
    #expect(SetDetailsDraft(name: "Wolfpack Renegades").canSave)
  }

  @Test func onlyRealChangesCount() {
    let set = EditableSet(setNumber: "6038", name: "Wolfpack Renegades", theme: "System")
    var draft = SetDetailsDraft(set)
    draft.name = "Wolfpack Renegades  "
    #expect(!draft.changes(set))
    draft.setNumber = "6038-1"
    #expect(!draft.changes(set))
    draft.theme = "Castle"
    #expect(draft.changes(set))
  }

  @Test func clearsImpossiblePieceCounts() {
    #expect(SetDetailsDraft(name: "A", pieceCount: 0).cleaned.pieceCount == nil)
    #expect(SetDetailsDraft(name: "A", pieceCount: -4).cleaned.pieceCount == nil)
    #expect(SetDetailsDraft(name: "A", pieceCount: 1).cleaned.pieceCount == 1)
  }

  @Test(arguments: [
    ("75316-1", "75316"),
    ("75316", "75316"),
    (" 6038-2 ", "6038"),
    ("Mixels", "Mixels"),
    ("col-12", "col-12"),
    ("-1", "-1"),
    ("853429-", "853429-"),
  ])
  func setNumbersDropTheCatalogSuffix(raw: String, expected: String) {
    #expect(SetDetailsDraft.cleanedSetNumber(raw) == expected)
  }

  @Test func themeChoicesAreSortedAndUnique() {
    let choices = SetDetailsDraft.themeChoices(from: ["Star Wars", "City", " star wars", "", "  ", "Ideas", "City"])
    #expect(choices == ["City", "Ideas", "Star Wars"])
  }
}

import Testing
@testable import NextBag

struct SetDeletionWordingTests {
  @Test func titleNamesOneSetOrCountsSeveral() {
    #expect(SetDeletionWording.confirmationTitle(count: 1, name: "Green Hill") == "Delete \u{201C}Green Hill\u{201D}?")
    #expect(SetDeletionWording.confirmationTitle(count: 1, name: "") == "Delete this set?")
    #expect(SetDeletionWording.confirmationTitle(count: 3, name: "Green Hill") == "Delete 3 sets?")
  }

  @Test func buttonCountsSeveral() {
    #expect(SetDeletionWording.buttonTitle(count: 1) == "Delete Set")
    #expect(SetDeletionWording.buttonTitle(count: 2) == "Delete 2 Sets")
  }

  @Test func messageSaysHowManyPhotosGoToo() {
    #expect(SetDeletionWording.confirmationMessage(setCount: 1, photoCount: 0) == "This removes it from all your devices.")
    #expect(SetDeletionWording.confirmationMessage(setCount: 1, photoCount: 1) == "This removes it from all your devices. Its photo goes too.")
    #expect(SetDeletionWording.confirmationMessage(setCount: 1, photoCount: 4) == "This removes it from all your devices. Its 4 photos go too.")
    #expect(SetDeletionWording.confirmationMessage(setCount: 2, photoCount: 1) == "This removes them from all your devices. Their 1 photo goes too.")
    #expect(SetDeletionWording.confirmationMessage(setCount: 2, photoCount: 5) == "This removes them from all your devices. Their 5 photos go too.")
  }

  @Test func undoToastNamesOneSetOrCountsSeveral() {
    #expect(SetDeletionWording.undoMessage(count: 1, name: "Green Hill") == "Green Hill deleted")
    #expect(SetDeletionWording.undoMessage(count: 1, name: "") == "1 sets deleted")
    #expect(SetDeletionWording.undoMessage(count: 2, name: "Green Hill") == "2 sets deleted")
  }
}

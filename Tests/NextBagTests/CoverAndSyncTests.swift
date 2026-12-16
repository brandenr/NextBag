import Foundation
import SwiftData
import Testing
@testable import NextBag

struct CoverPhotoRulesTests {
  @Test func markingACoverKeepsThePhotosRole() {
    let marked = SetPictureRules.caption(SetPictureRules.catalogCaption, markedAsCover: true)
    #expect(marked == "Cover photo · Catalog picture")
    #expect(SetPictureRules.isCover(caption: marked))
    #expect(SetPictureRules.role(ofCaption: marked) == .catalog)
    #expect(SetPictureRules.caption(marked, markedAsCover: false) == SetPictureRules.catalogCaption)
  }

  @Test func aPhotoWithNoCaptionBecomesJustTheCover() {
    let marked = SetPictureRules.caption("", markedAsCover: true)
    #expect(marked == SetPictureRules.coverCaption)
    #expect(SetPictureRules.role(ofCaption: marked) == .own)
    #expect(SetPictureRules.caption(marked, markedAsCover: false).isEmpty)
    // Marking twice doesn't stack the mark.
    #expect(SetPictureRules.caption(marked, markedAsCover: true) == marked)
  }

  @Test func aCaptionThatOnlyStartsLikeTheMarkIsNotACover() {
    #expect(!SetPictureRules.isCover(caption: "Cover photos from the box"))
    #expect(SetPictureRules.role(ofCaption: "Cover photos from the box") == .own)
  }

  @Test func thePickedCoverWinsOverTheNewestPhoto() {
    let captions = ["", SetPictureRules.caption(SetPictureRules.piecesCaption, markedAsCover: true), SetPictureRules.catalogCaption]
    #expect(SetPictureRules.coverIndex(captions: captions) == 1)
    // With none picked, the usual order: the user's newest photo.
    #expect(SetPictureRules.coverIndex(captions: ["", SetPictureRules.catalogCaption]) == 0)
    #expect(SetPictureRules.coverIndex(captions: []) == nil)
  }
}

@MainActor
struct ChooseCoverTests {
  @Test func choosingACoverMovesTheMark() throws {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let context = container.mainContext
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    context.insert(set)
    let older = SetPhoto(imageData: Data([1]), dateTaken: .distantPast)
    let newer = SetPhoto(imageData: Data([2]), caption: SetPictureRules.catalogCaption, dateTaken: .now)
    for photo in [older, newer] {
      context.insert(photo)
      photo.legoSet = set
    }
    try context.save()
    #expect(set.coverPhoto === older)

    set.chooseCover(newer)
    #expect(set.coverPhoto === newer)
    #expect(newer.role == .catalog)

    set.chooseCover(older)
    #expect(set.coverPhoto === older)
    #expect(!newer.isChosenCover)
    #expect(newer.caption == SetPictureRules.catalogCaption)

    set.chooseCover(nil)
    #expect(!older.isChosenCover)
    #expect(set.coverPhoto === older)
  }
}

struct SyncActivityTests {
  @Test func aStoreWithoutICloudIsOff() {
    var activity = SyncActivity(isEnabled: false)
    activity.record(id: UUID(), operation: .download, finished: false, succeeded: false)
    #expect(activity.state == .off)
    #expect(!activity.isFirstSyncRunning)
    #expect(activity.summary == "Not syncing with iCloud")
  }

  @Test func theFirstDownloadIsTrackedUntilItFinishes() {
    var activity = SyncActivity(isEnabled: true)
    #expect(activity.state == .waiting)
    #expect(activity.summary == nil)

    let download = UUID()
    activity.record(id: download, operation: .download, finished: false, succeeded: false)
    #expect(activity.state == .syncing)
    #expect(activity.isFirstSyncRunning)

    activity.record(id: download, operation: .download, finished: true, succeeded: true)
    #expect(activity.state == .upToDate)
    #expect(!activity.isFirstSyncRunning)

    // Later syncs don't bring the first-sync screen back.
    activity.record(id: UUID(), operation: .download, finished: false, succeeded: false)
    #expect(activity.state == .syncing)
    #expect(!activity.isFirstSyncRunning)
  }

  @Test func aFailedSyncSaysSoUntilOneSucceeds() {
    var activity = SyncActivity(isEnabled: true)
    let setup = UUID()
    activity.record(id: setup, operation: .setup, finished: false, succeeded: false)
    activity.record(id: setup, operation: .setup, finished: true, succeeded: false)
    #expect(activity.state == .failed)
    #expect(activity.summary != nil)

    let upload = UUID()
    activity.record(id: upload, operation: .upload, finished: false, succeeded: false)
    activity.record(id: upload, operation: .upload, finished: true, succeeded: true)
    #expect(activity.state == .waiting)
  }
}

@MainActor
struct PendingDeletesTests {
  private func makeIDs() throws -> (ModelContainer, PersistentIdentifier, PersistentIdentifier) {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let first = LegoSet(setNumber: "1", name: "One", theme: "")
    let second = LegoSet(setNumber: "2", name: "Two", theme: "")
    container.mainContext.insert(first)
    container.mainContext.insert(second)
    try container.mainContext.save()
    return (container, first.persistentModelID, second.persistentModelID)
  }

  @Test func undoBringsItemsBackWithoutDeleting() throws {
    let (_, first, _) = try makeIDs()
    let deletes = PendingDeletes(undoWindow: .seconds(60))
    var committed = 0
    deletes.schedule("One deleted", hiding: [first]) { committed += 1 }
    #expect(deletes.isHidden(first))

    deletes.undo()
    #expect(!deletes.isHidden(first))
    #expect(deletes.current == nil)
    deletes.commitNow()
    #expect(committed == 0)
  }

  @Test func aSecondDeleteFinishesTheFirst() throws {
    let (_, first, second) = try makeIDs()
    let deletes = PendingDeletes(undoWindow: .seconds(60))
    var committed: [String] = []
    deletes.schedule("One deleted", hiding: [first]) { committed.append("one") }
    deletes.schedule("Two deleted", hiding: [second]) { committed.append("two") }
    #expect(committed == ["one"])
    #expect(!deletes.isHidden(first))
    #expect(deletes.isHidden(second))

    deletes.commitNow()
    deletes.commitNow()
    #expect(committed == ["one", "two"])
  }

  @Test func theDeleteHappensWhenTheWindowPasses() async throws {
    let (_, first, _) = try makeIDs()
    let deletes = PendingDeletes(undoWindow: .milliseconds(10))
    var committed = false
    deletes.schedule("One deleted", hiding: [first]) { committed = true }
    for _ in 0..<200 where !committed {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(committed)
    #expect(!deletes.isHidden(first))
  }

  @Test func deleteAndSaveRemovesTheModels() throws {
    let (container, first, _) = try makeIDs()
    let context = container.mainContext
    let set = try #require(context.model(for: first) as? LegoSet)
    context.deleteAndSave([set], describing: "a set")
    let remaining = try context.fetch(FetchDescriptor<LegoSet>())
    #expect(remaining.map(\.name) == ["Two"])
  }

  @Test func deleteWithUndoHidesUntilTheWindowCloses() throws {
    let (container, first, _) = try makeIDs()
    let context = container.mainContext
    let set = try #require(context.model(for: first) as? LegoSet)
    let deletes = PendingDeletes(undoWindow: .seconds(60))

    context.deleteWithUndo([set], message: "One deleted", describing: "a set", through: deletes)
    #expect(deletes.isHidden(first))
    #expect(deletes.current?.message == "One deleted")
    #expect(try context.fetch(FetchDescriptor<LegoSet>()).count == 2)

    deletes.commitNow()
    #expect(try context.fetch(FetchDescriptor<LegoSet>()).map(\.name) == ["Two"])
  }

  @Test func deleteWithUndoDeletesAtOnceWithoutPendingDeletes() throws {
    let (container, first, _) = try makeIDs()
    let context = container.mainContext
    let set = try #require(context.model(for: first) as? LegoSet)

    context.deleteWithUndo([set], message: "One deleted", describing: "a set", through: nil)
    #expect(try context.fetch(FetchDescriptor<LegoSet>()).map(\.name) == ["Two"])
  }
}

struct SyncActivityFailureTests {
  @Test func aDownloadDoesntHideAFailingUpload() {
    var activity = SyncActivity(isEnabled: true)
    let upload = UUID()
    activity.record(id: upload, operation: .upload, finished: false, succeeded: false)
    activity.record(id: upload, operation: .upload, finished: true, succeeded: false)
    let download = UUID()
    activity.record(id: download, operation: .download, finished: false, succeeded: false)
    activity.record(id: download, operation: .download, finished: true, succeeded: true)
    #expect(activity.state == .failed)

    let retry = UUID()
    activity.record(id: retry, operation: .upload, finished: false, succeeded: false)
    activity.record(id: retry, operation: .upload, finished: true, succeeded: true)
    #expect(activity.state == .upToDate)
  }
}

struct SyncActivityLaunchTests {
  @Test func anEarlierDownloadMeansAnEmptyStoreIsReallyEmpty() {
    var activity = SyncActivity(isEnabled: true, hasImported: true)
    activity.record(id: UUID(), operation: .download, finished: false, succeeded: false)
    #expect(activity.state == .syncing)
    #expect(!activity.isFirstSyncRunning)
  }
}

@MainActor
struct ToggleCoverTests {
  @Test func togglingPicksThenDropsTheCoverAndSaves() throws {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let context = container.mainContext
    let set = LegoSet(setNumber: "1", name: "One", theme: "")
    context.insert(set)
    let photo = try #require(try set.addPhoto(TestImages.png(width: 4, height: 4)))

    try set.toggleCover(photo)
    #expect(set.isChosenCover(photo))
    #expect(SetPictureRules.isCover(caption: photo.caption))
    #expect(!context.hasChanges)

    try set.toggleCover(photo)
    #expect(!set.isChosenCover(photo))
    #expect(!SetPictureRules.isCover(caption: photo.caption))
    #expect(!context.hasChanges)
  }
}

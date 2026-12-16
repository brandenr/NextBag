import CoreGraphics
import Foundation
import ImageIO
import Observation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import NextBag

private struct Item: SetSortable, Equatable {
  var setNumber: String
  var name: String
  var theme: String
  var buildProgress: Double = 0
  var kind: SetKind = .project
  var storageSpot: String = ""
}

private let collection = [
  Item(setNumber: "21129", name: "The Mushroom Island", theme: "Minecraft", buildProgress: 0.5),
  Item(setNumber: "21126", name: "The Wither", theme: "Minecraft", buildProgress: 1),
  Item(setNumber: "60117", name: "Van and Caravan", theme: "City", kind: .built, storageSpot: "Blue bin"),
  Item(setNumber: "75360", name: "Yoda's Jedi Starfighter", theme: "Star Wars", kind: .newBuild),
  Item(setNumber: "", name: "Mystery set", theme: ""),
]

struct CollectionSnapshotTests {
  @Test(arguments: SetSortOrder.allCases)
  func matchesFilteringSearchingAndSortingSeparately(order: SetSortOrder) {
    for filter in SetKindFilter.allCases {
      for query in ["", "  the ", "bin", "zzz"] {
        let snapshot = CollectionSnapshot(collection, filter: filter, query: query, order: order)
        let expected = SetOrganizer.sections(
          for: SetOrganizer.filter(collection, by: filter).filter { SetOrganizer.matches($0, query: query) },
          order: order
        )
        #expect(snapshot.sections.map(\.title) == expected.map(\.title))
        #expect(snapshot.sections.map { $0.items.map(\.name) } == expected.map { $0.items.map(\.name) })
      }
    }
  }

  @Test func countsTheWholeCollectionWhateverTheSearch() {
    let snapshot = CollectionSnapshot(collection, filter: .project, query: "Wither", order: .theme)
    #expect(snapshot.all.count == 5)
    #expect(snapshot.counts == CollectionCounts(collection))
    #expect(snapshot.orderedItems.map(\.name) == ["The Wither"])
  }

  @Test func filterCountsMatchTheFilters() {
    let snapshot = CollectionSnapshot(collection, filter: .all, query: "", order: .name)
    for filter in SetKindFilter.allCases {
      #expect(snapshot.count(for: filter) == SetOrganizer.filter(collection, by: filter).count)
    }
  }

  @Test func anEmptyCollectionHasNothingToShow() {
    let snapshot = CollectionSnapshot([Item](), filter: .all, query: "", order: .progress)
    #expect(snapshot.isEmpty)
    #expect(snapshot.sections.isEmpty)
    #expect(snapshot.count(for: .built) == 0)
  }

  @Test func orderedItemsFollowTheSections() {
    let snapshot = CollectionSnapshot(collection, filter: .all, query: "", order: .theme)
    #expect(snapshot.orderedItems.map(\.name) == snapshot.sections.flatMap { $0.items.map(\.name) })
  }
}

struct SearchTests {
  @Test func anEmptyOrBlankSearchKeepsEverything() {
    #expect(SetOrganizer.search(collection, query: "") == collection)
    #expect(SetOrganizer.search(collection, query: "   \n") == collection)
  }

  @Test func searchesEveryFieldIgnoringCaseAndSpaces() {
    #expect(SetOrganizer.search(collection, query: " wither ").map(\.name) == ["The Wither"])
    #expect(SetOrganizer.search(collection, query: "60117").map(\.name) == ["Van and Caravan"])
    #expect(SetOrganizer.search(collection, query: "star wars").map(\.name) == ["Yoda's Jedi Starfighter"])
    #expect(SetOrganizer.search(collection, query: "BLUE BIN").map(\.name) == ["Van and Caravan"])
  }

  @Test func agreesWithMatchingOneSetAtATime() {
    for query in ["min", "21", "the", "bin", "nothing like it"] {
      #expect(SetOrganizer.search(collection, query: query) == collection.filter { SetOrganizer.matches($0, query: query) })
    }
  }
}

/// Set from an observation callback, which may run on any thread.
private final class Flag: @unchecked Sendable {
  var isSet = false
}

@MainActor
struct SyncMonitorTests {
  private func freshDefaults() -> UserDefaults {
    let name = "SyncMonitorTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  @Test func overlappingEventsDoNotRedrawWhatIsShown() {
    let monitor = SyncMonitor(isEnabled: true, defaults: freshDefaults(), observesStore: false)
    let first = UUID()
    let second = UUID()
    monitor.record(id: first, operation: .download, finished: false, succeeded: false)
    #expect(monitor.status.state == .syncing)

    let changed = Flag()
    withObservationTracking {
      _ = monitor.status
    } onChange: {
      changed.isSet = true
    }
    // More work starting and some of it ending keeps the same status.
    monitor.record(id: second, operation: .upload, finished: false, succeeded: false)
    monitor.record(id: second, operation: .upload, finished: true, succeeded: true)
    #expect(!changed.isSet)
    #expect(monitor.status.state == .syncing)

    monitor.record(id: first, operation: .download, finished: true, succeeded: true)
    #expect(changed.isSet)
    #expect(monitor.status.state == .upToDate)
  }

  @Test func theFirstDownloadIsRememberedForTheNextLaunch() {
    let defaults = freshDefaults()
    let monitor = SyncMonitor(isEnabled: true, defaults: defaults, observesStore: false)
    let id = UUID()
    monitor.record(id: id, operation: .download, finished: false, succeeded: false)
    #expect(monitor.status.isFirstSyncRunning)
    #expect(!defaults.bool(forKey: SettingsKey.hasImportedFromICloud))

    monitor.record(id: id, operation: .download, finished: true, succeeded: true)
    #expect(defaults.bool(forKey: SettingsKey.hasImportedFromICloud))

    let relaunched = SyncMonitor(isEnabled: true, defaults: defaults, observesStore: false)
    relaunched.record(id: UUID(), operation: .download, finished: false, succeeded: false)
    #expect(!relaunched.status.isFirstSyncRunning)
  }

  @Test func aFailedUploadDoesNotMarkADownload() {
    let defaults = freshDefaults()
    let monitor = SyncMonitor(isEnabled: true, defaults: defaults, observesStore: false)
    let id = UUID()
    monitor.record(id: id, operation: .upload, finished: false, succeeded: false)
    monitor.record(id: id, operation: .upload, finished: true, succeeded: false)
    #expect(monitor.status.state == .failed)
    #expect(monitor.status.summary != nil)
    #expect(!defaults.bool(forKey: SettingsKey.hasImportedFromICloud))
  }

  @Test func aStoreWithoutICloudStaysOff() {
    let monitor = SyncMonitor(isEnabled: false, defaults: freshDefaults(), observesStore: false)
    monitor.record(id: UUID(), operation: .download, finished: false, succeeded: false)
    #expect(monitor.status.state == .off)
    #expect(monitor.status.summary == "Not syncing with iCloud")
  }
}

/// Regression tests for the progress panel saving: quick taps used to save
/// stale snapshots, and on iPad and Mac one set's pending edits could be
/// saved or restored onto another set.
struct CoalescedEditsTests {
  @Test func aRunKeepsTheStateFromBeforeItsFirstEdit() {
    var edits = CoalescedEdits<String, Double>()
    var reads = 0
    let first = edits.begin("Hive Crawler") { reads += 1; return 0.2 }
    let second = edits.begin("Hive Crawler") { reads += 1; return 0.4 }
    #expect(reads == 1)
    #expect(edits.finish(first, for: "Hive Crawler") == nil)
    #expect(edits.finish(second, for: "Hive Crawler") == 0.2)
    #expect(!edits.hasPending("Hive Crawler"))
  }

  @Test func onlyTheLatestEditSaves() {
    var edits = CoalescedEdits<String, Int>()
    let first = edits.begin("Set") { 1 }
    let second = edits.begin("Set") { 2 }
    #expect(!edits.isLatest(first, for: "Set"))
    #expect(edits.isLatest(second, for: "Set"))
  }

  @Test func eachSetHasItsOwnRun() {
    var edits = CoalescedEdits<String, Double>()
    let wither = edits.begin("Wither") { 0.1 }
    let rover = edits.begin("Rover") { 0.7 }
    // A later edit on another set doesn't stop this one saving.
    #expect(edits.isLatest(wither, for: "Wither"))
    #expect(edits.finish(wither, for: "Wither") == 0.1)
    #expect(edits.finish(rover, for: "Rover") == 0.7)
  }

  @Test func aNewRunStartsAfterTheLastOneSaves() {
    var edits = CoalescedEdits<String, Double>()
    let first = edits.begin("Set") { 0 }
    _ = edits.finish(first, for: "Set")
    let next = edits.begin("Set") { 0.5 }
    #expect(edits.finish(next, for: "Set") == 0.5)
    #expect(edits.finish(next, for: "Set") == nil)
  }

  @Test func editNumbersNeverRepeatAcrossSets() {
    var edits = CoalescedEdits<String, Int>()
    let numbers = (0..<6).map { index in edits.begin(index.isMultiple(of: 2) ? "A" : "B") { index } }
    #expect(Set(numbers).count == numbers.count)
  }
}

/// Regression tests for the progress bar: bricks popping in while others
/// dropped, bricks slipping behind the gray socket, and the sockets
/// shifting as the percent label grew.
struct BrickProgressBarTests {
  @Test func aPlacedBrickSitsInItsSocket() {
    let pose = BrickSlotPose(isPlaced: true, reduceMotion: false)
    #expect(pose.lift == 0)
    #expect(pose.opacity == 1)
  }

  @Test func anEmptySlotKeepsItsBrickLiftedAndHidden() {
    let pose = BrickSlotPose(isPlaced: false, reduceMotion: false)
    #expect(pose.lift == -BrickSlotPose.liftHeight)
    #expect(pose.lift < 0)
    #expect(pose.opacity == 0)
  }

  @Test func reduceMotionFadesInPlace() {
    #expect(BrickSlotPose(isPlaced: false, reduceMotion: true).lift == 0)
    #expect(BrickSlotPose(isPlaced: false, reduceMotion: true).opacity == 0)
    #expect(BrickSlotPose(isPlaced: true, reduceMotion: true) == BrickSlotPose(isPlaced: true, reduceMotion: false))
  }

  @Test func theReservedLabelIsTheWidestOne() {
    let widest = BrickProgressMath.widestPercentLabel
    for step in 0...200 {
      let label = BrickProgressMath.percentLabel(progress: Double(step) / 200)
      #expect(label.count <= widest.count)
    }
    #expect(BrickProgressMath.percentLabel(progress: 1) == widest)
  }

  @Test(arguments: [(-0.5, "0%"), (0.0, "0%"), (0.354, "35%"), (1.0, "100%"), (3.0, "100%"), (Double.nan, "0%")])
  func percentLabelsStayInRange(progress: Double, label: String) {
    #expect(BrickProgressMath.percentLabel(progress: progress) == label)
  }

  /// Bag bars have as many slots as bags (up to 20). With 7 slots, five
  /// taps gave 0.71428…2, which used to show only 4 bricks.
  @Test(arguments: 1...20)
  func everyTapPlacesWholeBricks(slots: Int) {
    var progress = 0.0
    for expected in 1...slots {
      progress = BrickProgressMath.addingBrick(to: progress, slots: slots)
      #expect(BrickProgressMath.placedBricks(progress: progress, slots: slots) == expected)
    }
    for expected in stride(from: slots - 1, through: 0, by: -1) {
      progress = BrickProgressMath.removingBrick(from: progress, slots: slots)
      #expect(BrickProgressMath.placedBricks(progress: progress, slots: slots) == expected)
    }
    for done in 0...slots {
      #expect(BrickProgressMath.placedBricks(progress: Double(done) / Double(slots), slots: slots) == done)
    }
  }
}

/// Test images drawn in code, so no picture files are needed.
private enum TestImages {
  static func png(width: Int, height: Int) -> Data {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = context.makeImage()!
    let output = NSMutableData()
    let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    return output as Data
  }
}

struct ImageDownscalerTests {
  @Test func shrinksTheLongestEdgeKeepingTheShape() throws {
    let image = try #require(ImageDownscaler.image(from: TestImages.png(width: 400, height: 200), maxEdge: 100))
    #expect(image.width == 100)
    #expect(image.height == 50)
  }

  @Test func leavesASmallImageSmall() throws {
    let image = try #require(ImageDownscaler.image(from: TestImages.png(width: 40, height: 30), maxEdge: 2048))
    #expect(max(image.width, image.height) <= 40)
  }

  @Test func makesAJPEGThatDecodes() throws {
    let jpeg = try #require(ImageDownscaler.jpeg(from: TestImages.png(width: 300, height: 300), maxEdge: 64))
    let decoded = try #require(ImageDownscaler.image(from: jpeg, maxEdge: 1000))
    #expect(decoded.width == 64)
  }

  @Test func rejectsBytesThatAreNotAnImage() {
    #expect(ImageDownscaler.image(from: Data("not a photo".utf8), maxEdge: 100) == nil)
    #expect(ImageDownscaler.jpeg(from: Data(), maxEdge: 100) == nil)
  }
}

@MainActor
struct PhotoThumbnailCacheTests {
  private func photoID() throws -> (ModelContainer, PersistentIdentifier) {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let photo = SetPhoto(imageData: TestImages.png(width: 8, height: 8))
    container.mainContext.insert(photo)
    try container.mainContext.save()
    return (container, photo.persistentModelID)
  }

  private func decoded(edge: Int) throws -> DecodedImage {
    DecodedImage(try #require(ImageDownscaler.image(from: TestImages.png(width: edge, height: edge), maxEdge: edge)))
  }

  @Test func keepsEachSizeOfAPhotoApart() throws {
    let (container, id) = try photoID()
    _ = container
    let cache = PhotoThumbnailCache()
    let small = try decoded(edge: 16)
    cache[.init(photo: id, edge: 16)] = small
    #expect(cache[.init(photo: id, edge: 16)]?.cgImage === small.cgImage)
    #expect(cache[.init(photo: id, edge: 32)] == nil)
  }

  @Test func removingAThumbnailForgetsIt() throws {
    let (container, id) = try photoID()
    _ = container
    let cache = PhotoThumbnailCache()
    let key = PhotoThumbnailCache.Key(photo: id, edge: 16)
    cache[key] = try decoded(edge: 16)
    cache[key] = nil
    #expect(cache[key] == nil)
  }

  @Test func countsTheBitmapsBytes() throws {
    let image = try decoded(edge: 20)
    #expect(image.byteCount >= 20 * 20 * 4)
  }
}

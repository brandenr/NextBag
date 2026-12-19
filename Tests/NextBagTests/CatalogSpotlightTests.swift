import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagIntents
@testable import NextBagKit

/// Rebrickable's two downloads in miniature, gzipped: three sets (one with a
/// comma and a quote in its name, one with no pieces) and three themes.
private let setsGzip = Data(base64Encoded: "H4sIAAAAAAAC/y2Oy2rDMBBF9wb/g9F6aj2QEM4yIS1ZZFW6NhN7SJToYSQZkr+vG7q9HM49heoY1wARA8GLMEO9UaDRzbDN44K5FnDhOq7Zt401clAfEtjZeU8xujV0n+inFKH7OXwzUEJakFaCNVrCrdal7Dif5thnumQ3PfDiqZ9S4IFmh7xQLfzf2t+Xa9tIoQe7XXyhx+erOz4XnzLlzawU6EGDVEZD2xghzF/JPqVHx9hpJiyMvQv0mxMb9AuwqYFD3gAAAA==")!
private let themesGzip = Data(base64Encoded: "H4sIAAAAAAAC/8tM0clLzE3VKUgsSs0ric9M4TI0tdAJLkksUghPLCrW4TI0N9QJzSnJzE0sSVVwzs/JSU0uyS9SCE4tykwt1gEq5jKxNNHxTM7PAyoGALAc0bxOAAAA")!

private let falcon = CatalogSet(
  setNumber: "75192-1", name: "Millennium Falcon, UCS", theme: "Star Wars", year: 2017, pieceCount: 7541,
  imageURL: URL(string: "https://cdn.rebrickable.com/media/sets/75192-1.jpg")
)
private let explorer = CatalogSet(setNumber: "10497-1", name: "Galaxy Explorer", theme: "Icons", year: 2022, pieceCount: 1254)

private func downloads(version: String = "Wed, 18 Dec 2026 06:00:00 GMT") -> FakeHTTPClient {
  FakeHTTPClient([
    "/media/downloads/sets.csv.gz": [.init(status: 200, body: "", data: setsGzip, headers: ["Last-Modified": version])],
    "/media/downloads/themes.csv.gz": [.init(status: 200, body: "", data: themesGzip)],
  ])
}

struct CatalogDownloadTests {
  @Test func gzipUnpacksAndRejectsOtherData() throws {
    let text = String(decoding: try Gzip.decompress(themesGzip), as: UTF8.self)
    #expect(text.hasPrefix("id,name,parent_id\n158,Star Wars,"))
    #expect(throws: Gzip.Failure.notGzip) { try Gzip.decompress(Data("id,name".utf8)) }
    #expect(throws: (any Error).self) { try Gzip.decompress(themesGzip.prefix(20)) }
    // A file the server already unpacked comes through as it is.
    #expect(try Gzip.decompressIfNeeded(Data("id,name".utf8)) == Data("id,name".utf8))
  }

  @Test func csvReadsQuotesCommasAndLineBreaks() {
    let csv = "a,b,c\r\n1,\"two, three\",\"say \"\"hi\"\"\"\n\n2,\"line\nbreak\",\n"
    #expect(CSVReader.rows(Data(csv.utf8)) == [
      ["a", "b", "c"],
      ["1", "two, three", "say \"hi\""],
      ["2", "line\nbreak", ""],
    ])
    #expect(CSVReader.records(Data("x,y\n1,2".utf8)) == [["x": "1", "y": "2"]])
  }

  @Test func theListHasSetsWithPiecesAndTopLevelThemes() async throws {
    let outcome = try await CatalogSetDownload(http: downloads()).fetch(ifChangedFrom: nil)
    #expect(outcome == .updated(sets: [falcon, explorer], version: "Wed, 18 Dec 2026 06:00:00 GMT"))
  }

  @Test func anUnchangedFileIsNotDownloadedOrParsedAgain() async throws {
    let version = "Wed, 18 Dec 2026 06:00:00 GMT"
    let notModified = FakeHTTPClient(["/media/downloads/sets.csv.gz": [.init(status: 304, body: "")]])
    #expect(try await CatalogSetDownload(http: notModified).fetch(ifChangedFrom: version) == .unchanged)
    #expect(notModified.requests.first?.value(forHTTPHeaderField: "If-Modified-Since") == version)

    // A server that ignores the question but sends the same date.
    let same = downloads(version: version)
    #expect(try await CatalogSetDownload(http: same).fetch(ifChangedFrom: version) == .unchanged)
    #expect(same.requests.count == 1)
  }
}

struct CatalogSpotlightListTests {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func ownedSetsAreLeftOutWhateverTheirSuffix() {
    #expect(CatalogSpotlightList.wanted(from: [falcon, explorer], owned: ["75192", ""]) == [explorer])
  }

  @Test func onlyChangedSetsAreIndexedAgain() {
    let list = CatalogSpotlightList(version: "1", checkedAt: start, sets: [falcon, explorer], indexedNumbers: ["75192-1", "10497-1"])
    var renamed = explorer
    renamed.name = "Galaxy Explorer (Icons)"
    let newcomer = CatalogSet(setNumber: "10300-1", name: "Time Machine", theme: "Icons")

    let changes = list.changes(to: [falcon, renamed, newcomer], owned: [])
    #expect(changes.toIndex == [renamed, newcomer])
    #expect(changes.toRemove.isEmpty)
  }

  @Test func aSetJoiningTheCollectionLeavesAndOneLeavingComesBack() {
    let list = CatalogSpotlightList(version: "1", checkedAt: start, sets: [falcon, explorer], indexedNumbers: ["75192-1"])
    let changes = list.changes(to: [falcon, explorer], owned: ["75192"])
    #expect(changes.toRemove == ["75192-1"])
    #expect(changes.toIndex == [explorer])

    let after = list.applying(changes, sets: [falcon, explorer], version: "1", checkedAt: start)
    #expect(after.indexedNumbers == ["10497-1"])
    #expect(after.changes(to: [falcon, explorer], owned: ["75192"]).isEmpty)
  }

  @Test func aCheckIsDueAfterAWeek() {
    let list = CatalogSpotlightList(version: "1", checkedAt: start, sets: [], indexedNumbers: [])
    #expect(!list.isDue(now: start.addingTimeInterval(6 * 24 * 60 * 60)))
    #expect(list.isDue(now: start.addingTimeInterval(7 * 24 * 60 * 60)))
  }
}

/// Records what would be written to Spotlight.
private final nonisolated class RecordingWriter: CatalogSpotlightWriter, @unchecked Sendable {
  private let lock = NSLock()
  private var log: [String] = []
  var entries: [String] { lock.withLock { log } }

  func index(_ sets: [CatalogSet]) async throws {
    lock.withLock { log.append("index " + sets.map(\.setNumber).joined(separator: " ")) }
  }

  func remove(_ setNumbers: [String]) async throws {
    lock.withLock { log.append("remove " + setNumbers.joined(separator: " ")) }
  }

  func removeAll() async throws {
    lock.withLock { log.append("remove all") }
  }
}

struct CatalogSpotlightIndexerTests {
  private func makeContainer() throws -> ModelContainer {
    let schema = NextBagStore.schema
    return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  private func temporaryDefaults() throws -> (UserDefaults, String) {
    let suite = "CatalogSpotlightIndexerTests-\(UUID().uuidString)"
    return (try #require(UserDefaults(suiteName: suite)), suite)
  }

  @Test func aFailedFirstDownloadStaysFailedUntilOneSucceeds() async throws {
    let (defaults, suite) = try temporaryDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let folder = FileManager.default.temporaryDirectory.appending(path: "CatalogSpotlight-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let writer = RecordingWriter()
    let indexer = CatalogSpotlightIndexer(
      container: try makeContainer(),
      http: FakeHTTPClient([:]),
      store: CatalogSpotlightStore(file: folder.appending(path: "list.json")),
      writer: writer,
      defaults: defaults
    )

    indexer.setEnabled(true)
    await indexer.finishWork()
    #expect(indexer.status == .failed)
    // A change in the collection has no list to work from.
    indexer.ownedSetsChanged()
    await indexer.finishWork()
    #expect(indexer.status == .failed)
    #expect(writer.entries.isEmpty)
  }

  @Test func startingWhileOffClearsWhatAnEarlierSessionLeft() async throws {
    let (defaults, suite) = try temporaryDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let folder = FileManager.default.temporaryDirectory.appending(path: "CatalogSpotlight-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = CatalogSpotlightStore(file: folder.appending(path: "list.json"))
    await store.save(CatalogSpotlightList(version: "1", checkedAt: .now, sets: [explorer], indexedNumbers: ["10497-1"]))
    let writer = RecordingWriter()
    let indexer = CatalogSpotlightIndexer(container: try makeContainer(), http: FakeHTTPClient([:]), store: store, writer: writer, defaults: defaults)

    indexer.start()
    await indexer.finishWork()
    #expect(writer.entries == ["remove all"])
    #expect(!store.exists)
  }

  @Test func turningItOnIndexesUnownedSetsFollowsTheCollectionAndTurningItOffClears() async throws {
    let container = try makeContainer()
    container.mainContext.insert(LegoSet(setNumber: "75192", name: "Millennium Falcon", theme: "Star Wars"))
    try container.mainContext.save()
    let folder = FileManager.default.temporaryDirectory.appending(path: "CatalogSpotlight-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = "CatalogSpotlightIndexerTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let writer = RecordingWriter()
    let indexer = CatalogSpotlightIndexer(
      container: container,
      http: downloads(),
      store: CatalogSpotlightStore(file: folder.appending(path: "list.json")),
      writer: writer,
      defaults: defaults
    )

    indexer.start()
    await indexer.finishWork()
    #expect(writer.entries.isEmpty)
    #expect(indexer.status == .off)

    indexer.setEnabled(true)
    await indexer.finishWork()
    #expect(defaults.bool(forKey: SettingsKey.catalogSpotlightEnabled))
    #expect(writer.entries == ["remove all", "index 10497-1"])
    guard case .ready(count: 1, _) = indexer.status else {
      Issue.record("Expected one set in Spotlight, got \(indexer.status)")
      return
    }

    // The owned set leaves the collection: it comes back as a catalog set.
    let owned = try container.mainContext.fetch(FetchDescriptor<LegoSet>())
    for set in owned { container.mainContext.delete(set) }
    try container.mainContext.save()
    indexer.ownedSetsChanged()
    await indexer.finishWork()
    #expect(writer.entries.last == "index 75192-1")

    indexer.setEnabled(false)
    await indexer.finishWork()
    #expect(writer.entries.last == "remove all")
    #expect(indexer.status == .off)
    #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "list.json").path(percentEncoded: false)))
  }
}

import CoreGraphics
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import NextBag
@testable import NextBagIntents
@testable import NextBagKit

// MARK: Fakes

private nonisolated struct FakeRecognizer: PartRecognizer {
  var items: [RecognizedItem] = []
  var failure: ServiceError?
  var delay: Duration = .zero

  func recognize(imageData: Data) async throws -> [RecognizedItem] {
    if delay > .zero { try await Task.sleep(for: delay) }
    if let failure { throw failure }
    return items
  }
}

private nonisolated final class FakeCatalog: PartialSetCatalog, Sendable {
  let setsByPart: [String: [CatalogSet]]
  let failure: ServiceError?
  let delay: Duration
  private let askedCount = Mutex(0)

  init(setsByPart: [String: [CatalogSet]] = [:], failure: ServiceError? = nil, delay: Duration = .zero) {
    self.setsByPart = setsByPart
    self.failure = failure
    self.delay = delay
  }

  var asked: Int { askedCount.withLock { $0 } }

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    askedCount.withLock { $0 += 1 }
    if delay > .zero { try await Task.sleep(for: delay) }
    if let failure { throw failure }
    return setsByPart[partNumber] ?? []
  }
}

/// Never answers in time.
private nonisolated struct StalledHTTPClient: HTTPClient {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    try await Task.sleep(for: .seconds(30))
    throw ServiceError.notFound
  }
}

private func catalogSet(_ number: String, _ name: String = "A set") -> CatalogSet {
  CatalogSet(setNumber: number, name: name, theme: "Star Wars")
}

private func part(_ id: String, _ confidence: Double = 0.9) -> RecognizedItem {
  RecognizedItem(kind: .part, itemID: id, name: "Part \(id)", confidence: confidence)
}

private func wholeSet(_ number: String, _ confidence: Double = 0.9) -> RecognizedItem {
  RecognizedItem(kind: .set, itemID: number, name: "Set \(number)", confidence: confidence)
}

private func search(_ recognizer: FakeRecognizer, _ catalog: FakeCatalog) -> PhotoSetSearch {
  PhotoSetSearch(recognizer: recognizer, finder: SetFinder(catalog: catalog))
}

// MARK: Time limits and images

struct TimeLimitTests {
  @Test func aFastAnswerComesBack() async throws {
    let value = try await TimeLimit.run(.seconds(5)) { 42 }
    #expect(value == 42)
  }

  @Test func aSlowAnswerGivesNil() async throws {
    let value = try await TimeLimit.run(.milliseconds(50)) { () async throws -> Int in
      try await Task.sleep(for: .seconds(30))
      return 1
    }
    #expect(value == nil)
  }

  @Test func aNilAnswerIsKept() async {
    let value = await TimeLimit.runOrNil(.seconds(5)) { () async -> Int? in nil }
    #expect(value == .some(nil))
  }

  // Generous: on a busy runner the whole suite takes over a minute, and
  // the limit only has to catch a hang.
  @Test(.timeLimit(.minutes(10)))
  func theDeadlineDoesNotWaitForWorkThatIgnoresCancellation() async throws {
    // Like a shared request another caller started: awaiting its value
    // doesn't stop when this caller is cancelled. It only ends once the
    // stream finishes, after the deadline has answered, so waiting for it
    // would hang here.
    let (gate, opener) = AsyncStream<Void>.makeStream()
    let shared = Task.detached { () -> Int in
      for await _ in gate {}
      return 1
    }
    let value = try await TimeLimit.run(.milliseconds(50)) { await shared.value }
    #expect(value == nil)
    opener.finish()
    #expect(await shared.value == 1)
  }

  @Test func cancellingTheCallerThrows() async {
    let caller = Task {
      try await TimeLimit.run(.seconds(30)) { () async throws -> Int in
        try await Task.sleep(for: .seconds(30))
        return 1
      }
    }
    caller.cancel()
    await #expect(throws: CancellationError.self) { try await caller.value }
  }

  @Test func aFailureIsThrown() async {
    await #expect(throws: ServiceError.self) {
      try await TimeLimit.run(.seconds(5)) { () async throws -> Int in throw ServiceError.notFound }
    }
  }
}

struct ImageDownscalerFrameTests {
  private func image(width: Int, height: Int) -> CGImage {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
  }

  @Test func aLargeFrameShrinksToTheLongestEdge() throws {
    let jpeg = try #require(ImageDownscaler.jpeg(from: image(width: 2000, height: 1000), maxEdge: 500))
    let size = try #require(TestImages.pixelSize(of: jpeg))
    #expect(size.width == 500)
    #expect(size.height == 250)
  }

  @Test func aSmallFrameKeepsItsSize() throws {
    let jpeg = try #require(ImageDownscaler.jpeg(from: image(width: 300, height: 200), maxEdge: 500))
    let size = try #require(TestImages.pixelSize(of: jpeg))
    #expect(size.width == 300)
    #expect(size.height == 200)
  }
}

// MARK: The shared photo search

struct PhotoSetSearchTests {
  @Test func nothingRecognizedDoesNotAskTheCatalog() async {
    let catalog = FakeCatalog()
    let result = await search(FakeRecognizer(), catalog).findSets(for: [], ownedSetNumbers: [])
    #expect(result.candidates.isEmpty)
    #expect(result.findFailure == nil)
    #expect(catalog.asked == 0)
  }

  @Test func aCatalogFailureKeepsWhatWasRecognized() async {
    let catalog = FakeCatalog(failure: .rateLimited)
    let result = await search(FakeRecognizer(), catalog).findSets(for: [part("3001")], ownedSetNumbers: [])
    #expect(result.recognized.map(\.itemID) == ["3001"])
    #expect(result.candidates.isEmpty)
    #expect(result.findFailure != nil)
  }

  @Test func runRecognizesThenFinds() async throws {
    let catalog = FakeCatalog(setsByPart: ["3001": [catalogSet("75192-1")]])
    let result = try await search(FakeRecognizer(items: [part("3001")]), catalog)
      .run(upload: Data([1]), ownedSetNumbers: ["75192"])
    #expect(result.candidates.map(\.set.setNumber) == ["75192-1"])
    #expect(result.candidates.first?.isOwned == true)
  }

  @Test func onlyNamedSetsAreOfferedWithoutTheCatalog() {
    let finder = SetFinder(catalog: FakeCatalog())
    let candidates = finder.recognizedSetsOnly(
      [part("3001"), wholeSet("6038-1"), wholeSet("21129-1", 0.1)],
      ownedSetNumbers: ["6038"]
    )
    #expect(candidates.map(\.set.setNumber) == ["6038-1"])
    #expect(candidates.first?.isOwned == true)
    #expect(candidates.first?.matchedWholeSet == true)
  }
}

// MARK: Visual Intelligence lookups

struct VisualLookupTests {
  @Test func ownedSetsComeFirstThenCatalogSetsThenPieces() async {
    let catalog = FakeCatalog(setsByPart: [
      "3001": [catalogSet("10001-1"), catalogSet("75192-1"), catalogSet("10002-1")],
    ])
    let lookup = VisualLookup(search: search(FakeRecognizer(items: [part("3001")]), catalog))
    let matches = await lookup.matches(upload: Data([1]), ownedSetNumbers: ["75192"])

    #expect(matches.count == 4)
    guard case .ownedSet(let owned) = matches[0] else {
      Issue.record("The owned set should come first")
      return
    }
    #expect(owned.setNumber == "75192-1")
    #expect(matches[1...2].allSatisfy { if case .catalogSet = $0 { true } else { false } })
    #expect(matches[3] == .piece(part("3001")))
  }

  @Test func theListIsShort() async {
    let sets = (1...20).map { catalogSet("\(1000 + $0)-1") }
    let recognized = [part("a"), part("b"), part("c"), part("d"), part("e", 0.1)]
    let catalog = FakeCatalog(setsByPart: ["a": sets])
    let lookup = VisualLookup(search: search(FakeRecognizer(items: recognized), catalog), maximumSets: 5, maximumPieces: 2)
    let matches = await lookup.matches(upload: Data([1]), ownedSetNumbers: [])

    let pieces = matches.compactMap { if case .piece(let item) = $0 { item.itemID } else { nil } }
    #expect(matches.count == 7)
    #expect(pieces == ["a", "b"])
  }

  @Test func anOwnedSetIsKeptPastTheStrongerCatalogMatches() async {
    // 35 strong catalog matches would push a weak owned match past the
    // finder's usual 30-candidate cut before owned sets go first.
    let strong = (1...35).map { catalogSet("\(2000 + $0)-1") }
    let weak = (1...99).map { catalogSet("\(5000 + $0)-1") } + [catalogSet("99999-1", "Owned")]
    let catalog = FakeCatalog(setsByPart: ["a": strong, "b": weak])
    let recognizer = FakeRecognizer(items: [part("a", 0.95), part("b", 0.3)])
    let lookup = VisualLookup(search: search(recognizer, catalog))
    let matches = await lookup.matches(upload: Data([1]), ownedSetNumbers: ["99999"])

    #expect(matches.first == .ownedSet(catalogSet("99999-1", "Owned")))
  }

  @Test func aFailedRecognitionGivesNothing() async {
    let lookup = VisualLookup(search: search(FakeRecognizer(failure: .badResponse(statusCode: 503)), FakeCatalog()))
    #expect(await lookup.matches(upload: Data([1]), ownedSetNumbers: []).isEmpty)
  }

  @Test func aSlowRecognitionGivesNothing() async {
    let recognizer = FakeRecognizer(items: [part("3001")], delay: .seconds(30))
    let lookup = VisualLookup(search: search(recognizer, FakeCatalog()), recognitionLimit: .milliseconds(50))
    #expect(await lookup.matches(upload: Data([1]), ownedSetNumbers: []).isEmpty)
  }

  @Test func nothingRecognizedGivesNothing() async {
    let catalog = FakeCatalog()
    let lookup = VisualLookup(search: search(FakeRecognizer(), catalog))
    #expect(await lookup.matches(upload: Data([1]), ownedSetNumbers: []).isEmpty)
    #expect(catalog.asked == 0)
  }

  @Test func aSlowCatalogStillOffersNamedSetsAndPieces() async {
    let catalog = FakeCatalog(setsByPart: ["3001": [catalogSet("1-1")]], delay: .seconds(30))
    let recognizer = FakeRecognizer(items: [wholeSet("6038-1"), part("3001")])
    let lookup = VisualLookup(search: search(recognizer, catalog), findingLimit: .milliseconds(50))
    let matches = await lookup.matches(upload: Data([1]), ownedSetNumbers: ["6038"])

    #expect(matches.count == 2)
    if case .ownedSet(let set) = matches.first {
      #expect(set.setNumber == "6038-1")
    } else {
      Issue.record("The named set should be offered as owned")
    }
    #expect(matches.last == .piece(part("3001")))
  }

  @Test func withoutACatalogKeyPiecesAreStillOffered() async {
    let catalog = FakeCatalog(failure: .notConfigured(feature: "Set catalog"))
    let lookup = VisualLookup(search: search(FakeRecognizer(items: [part("3001")]), catalog))
    #expect(await lookup.matches(upload: Data([1]), ownedSetNumbers: []) == [.piece(part("3001"))])
  }
}

// MARK: Entities, thumbnails and the navigator

struct VisualSearchEntityTests {
  @Test func aCatalogSetDescribesItself() {
    let set = CatalogSet(setNumber: "75192-1", name: "Millennium Falcon", theme: "Star Wars", year: 2017)
    #expect(set.detailLine == "#75192 · Star Wars · 2017")
    #expect(CatalogSet(setNumber: "6038-1", name: "Wolfpack", theme: " ").detailLine == "#6038")

    let entity = CatalogSetEntity(set)
    #expect(entity.id == "75192-1")
    #expect(entity.name == "Millennium Falcon")
    #expect(entity.detailLine == "#75192 · Star Wars · 2017")
  }

  @Test func aPieceIsFoundAgainByItsNumber() async throws {
    let entity = PieceEntity(part("3001"))
    #expect(entity.id == "3001")
    #expect(entity.name == "Part 3001")
    let again = try await PieceEntityQuery().entities(for: ["3001"])
    #expect(again.map(\.id) == ["3001"])
  }

  @Test func thumbnailsAreMadeInTimeOrLeftOut() async throws {
    let fetcher = CatalogPictureFetcher(catalog: FakeCatalog(), http: StalledHTTPClient(), maxEdge: SetEntity.thumbnailEdge)
    let thumbnails = await VisualSearchThumbnails.make(
      [
        .photo(TestImages.png(width: 1200, height: 900)),
        .picture(nil),
        .picture(URL(string: "https://cdn.example.com/set.jpg")),
      ],
      fetcher: fetcher,
      limit: .milliseconds(200)
    )

    #expect(thumbnails.count == 3)
    let size = try #require(thumbnails[0].flatMap { TestImages.pixelSize(of: $0) })
    #expect(max(size.width, size.height) == SetEntity.thumbnailEdge)
    #expect(thumbnails[1] == nil)
    #expect(thumbnails[2] == nil)
  }

  @Test func theNavigatorCarriesEachKindOfRequest() {
    let navigator = SetNavigator()
    navigator.show(.catalogSet(number: "75192-1"))
    #expect(navigator.request == .catalogSet(number: "75192-1"))
    #expect(navigator.requestedSet == nil)

    navigator.show(.piece(partNumber: "3001"))
    #expect(navigator.request == .piece(partNumber: "3001"))

    navigator.show(.photoMatches(jpeg: Data([1, 2])))
    #expect(navigator.request == .photoMatches(jpeg: Data([1, 2])))
    navigator.clearRequest()
    #expect(navigator.request == nil)
  }
}

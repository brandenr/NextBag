import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import NextBag
@testable import NextBagKit

// MARK: - Fakes

/// A catalog that knows a few sets and their picture addresses.
private nonisolated struct PictureCatalog: PartialSetCatalog {
  var imageURLs: [String: URL?] = [:]
  var notConfigured = false

  func set(number: String) async throws -> CatalogSet {
    if notConfigured { throw ServiceError.notConfigured(feature: "Set catalog") }
    guard let url = imageURLs[number] else { throw ServiceError.notFound }
    return CatalogSet(setNumber: "\(number)-1", name: "Set \(number)", theme: "City", imageURL: url)
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

/// Answers every download with the same bytes and status, and records requests.
private final nonisolated class ImageHTTPClient: HTTPClient, @unchecked Sendable {
  let status: Int
  let body: Data
  private let lock = NSLock()
  private var recorded: [URLRequest] = []

  init(status: Int = 200, body: Data) {
    self.status = status
    self.body = body
  }

  var requests: [URLRequest] { lock.withLock { recorded } }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    lock.withLock { recorded.append(request) }
    if let error = ServiceError(httpStatus: status) { throw error }
    return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
  }
}

/// A picture source with canned answers per set number, and an optional
/// hook that runs during each lookup.
/// Instructions that always fail with one error.
private nonisolated struct FailingInstructions: InstructionsProvider {
  let error: ServiceError
  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet] { throw error }
}

private nonisolated struct FakePictureSource: SetPictureSource {
  var answers: [String: Result<Data, ServiceError>] = [:]
  var during: (@Sendable (String) async -> Void)?

  func picture(forSetNumber setNumber: String) async throws -> Data {
    await during?(setNumber)
    guard let answer = answers[setNumber] else { throw ServiceError.notFound }
    return try answer.get()
  }
}

/// Counts how many lookups run at once.
private actor ConcurrencyGauge {
  private var current = 0
  private(set) var peak = 0

  func enter() {
    current += 1
    peak = max(peak, current)
  }

  func leave() { current -= 1 }
}

/// Stands in for a `LegoSet`. Tests run on the main actor, so the lock-free
/// state is only ever touched from there.
private final nonisolated class FakeTarget: CatalogPictureTarget, @unchecked Sendable {
  var setNumber: String
  var hasPicture: Bool
  var isGone = false
  private(set) var attached: Data?

  init(_ setNumber: String, hasPicture: Bool = false) {
    self.setNumber = setNumber
    self.hasPicture = hasPicture
  }

  var needsCatalogPicture: Bool { !hasPicture && SetPictureRules.hasCatalogNumber(setNumber) }

  var saveFails = false

  func attachCatalogPicture(_ jpeg: Data) throws -> Bool {
    guard !isGone else { return false }
    if saveFails { throw CocoaError(.fileWriteOutOfSpace) }
    attached = jpeg
    hasPicture = true
    return true
  }
}

private let jpeg = Data("jpeg".utf8)

// MARK: - Which photo shows

struct SetPictureRulesTests {
  @Test func captionsTheAppWritesMarkTheirRole() {
    #expect(SetPictureRules.role(ofCaption: SetPictureRules.catalogCaption) == .catalog)
    #expect(SetPictureRules.role(ofCaption: SetPictureRules.piecesCaption) == .pieces)
    #expect(SetPictureRules.role(ofCaption: "") == .own)
    #expect(SetPictureRules.role(ofCaption: "Finished on the shelf") == .own)
  }

  @Test func theUsersNewestPhotoWins() {
    #expect(SetPictureRules.coverIndex(roles: [.catalog, .own, .pieces, .own]) == 1)
    #expect(SetPictureRules.coverIndex(roles: [.own, .catalog]) == 0)
  }

  @Test func theCatalogPictureBeatsLoosePieces() {
    #expect(SetPictureRules.coverIndex(roles: [.pieces, .catalog]) == 1)
    #expect(SetPictureRules.coverIndex(roles: [.pieces]) == 0)
    #expect(SetPictureRules.coverIndex(roles: []) == nil)
  }

  @Test func onlyNumberedSetsWithoutAPictureNeedOne() {
    #expect(SetPictureRules.needsCatalogPicture(setNumber: "70708", roles: []))
    #expect(SetPictureRules.needsCatalogPicture(setNumber: "70708", roles: [.pieces]))
    #expect(!SetPictureRules.needsCatalogPicture(setNumber: "70708", roles: [.own]))
    #expect(!SetPictureRules.needsCatalogPicture(setNumber: "70708", roles: [.catalog, .pieces]))
    #expect(!SetPictureRules.needsCatalogPicture(setNumber: "", roles: []))
    #expect(!SetPictureRules.needsCatalogPicture(setNumber: "Mixels", roles: []))
  }
}

// MARK: - Fetching one picture

struct CatalogPictureFetcherTests {
  private let url = URL(string: "https://cdn.rebrickable.com/media/sets/70708-1.jpg")!

  @Test func downloadsAndShrinksThePicture() async throws {
    let http = ImageHTTPClient(body: TestImages.png(width: 1600, height: 1200))
    let fetcher = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": url]), http: http, maxEdge: 400)
    let data = try await fetcher.picture(forSetNumber: "70708")
    let size = try #require(TestImages.pixelSize(of: data))
    #expect(max(size.width, size.height) == 400)
    #expect(http.requests.map(\.url) == [url])
    // The key belongs to the catalog's API, never the image download.
    #expect(http.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
  }

  @Test func aSetWithoutAPictureIsNotFound() async {
    let fetcher = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": nil]), http: ImageHTTPClient(body: Data()))
    await #expect(throws: ServiceError.notFound) { try await fetcher.picture(forSetNumber: "70708") }
  }

  @Test func onlySecureAddressesAreDownloaded() async {
    let http = ImageHTTPClient(body: TestImages.png(width: 10, height: 10))
    let plain = URL(string: "http://example.com/70708.jpg")!
    let fetcher = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": plain]), http: http)
    await #expect(throws: ServiceError.notFound) { try await fetcher.picture(forSetNumber: "70708") }
    #expect(http.requests.isEmpty)
  }

  @Test func aMissingDownloadIsNotFound() async {
    let fetcher = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": url]), http: ImageHTTPClient(status: 404, body: Data()))
    await #expect(throws: ServiceError.notFound) { try await fetcher.picture(forSetNumber: "70708") }
  }

  @Test func bytesThatArentAPictureAreUnreadable() async {
    let fetcher = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": url]), http: ImageHTTPClient(body: Data("<html>".utf8)))
    await #expect(throws: ServiceError.unreadableResponse) { try await fetcher.picture(forSetNumber: "70708") }
  }

  @Test func aFailedDownloadBesideDetailsIsMarkedForAnotherTry() async throws {
    let broken = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": url]), http: ImageHTTPClient(body: Data("<html>".utf8)))
    let fill = try await broken.fill(forSetNumber: "70708", needs: [.picture, .details])
    #expect(fill.details != nil)
    #expect(fill.picture == nil)
    #expect(fill.pictureDownloadFailed)

    // No picture in the catalog at all is a real answer.
    let none = CatalogPictureFetcher(catalog: PictureCatalog(imageURLs: ["70708": nil]), http: ImageHTTPClient(body: Data()))
    #expect(try await !none.fill(forSetNumber: "70708", needs: [.picture, .details]).pictureDownloadFailed)
  }
}

// MARK: - Filling in every missing picture

struct CatalogPictureBackfillTests {
  @Test func fillsOnlySetsThatNeedAPictureAndCountsTheRest() async {
    let targets = [
      FakeTarget("70708"),
      FakeTarget("6038", hasPicture: true),
      FakeTarget("Mixels"),
      FakeTarget("99999"),
      FakeTarget("21129"),
    ]
    let source = FakePictureSource(answers: [
      "70708": .success(jpeg),
      "21129": .failure(.unreadableResponse),
    ])
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start(targets, source: source)
    #expect(backfill.phase == .running(done: 0, total: 3))
    await backfill.waitUntilDone()

    #expect(backfill.phase == .finished(.init(added: 1, notFound: 1, failed: 1)))
    #expect(targets[0].attached == jpeg)
    #expect(targets[1].attached == nil)
    #expect(targets[2].attached == nil)
  }

  @Test func aSetThatGotAPhotoMeanwhileIsSkipped() async {
    let first = FakeTarget("70708")
    let second = FakeTarget("75316")
    let source = FakePictureSource(answers: ["70708": .success(jpeg), "75316": .success(jpeg)]) { number in
      // The user adds a photo to the second set while the first downloads.
      if number == "70708" { second.hasPicture = true }
    }
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start([first, second], source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .finished(.init(added: 1)))
    #expect(second.attached == nil)
  }

  @Test func aSetRenumberedDuringItsDownloadKeepsNoPicture() async {
    let target = FakeTarget("70708")
    let source = FakePictureSource(answers: ["70708": .success(jpeg)]) { _ in
      // Edit Details or iCloud changes the number while the old one
      // downloads. The lookup runs off the main actor, so hop there first.
      await MainActor.run { target.setNumber = "70705" }
    }
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start([target], source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .finished(.init()))
    #expect(target.attached == nil)
    #expect(target.needsCatalogPicture)
  }

  @Test func aPictureThatCouldntBeSavedCountsAsFailed() async {
    let full = FakeTarget("70708")
    full.saveFails = true
    let next = FakeTarget("75316")
    let source = FakePictureSource(answers: ["70708": .success(jpeg), "75316": .success(jpeg)])
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start([full, next], source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .finished(.init(added: 1, failed: 1)))
    #expect(full.attached == nil)
    #expect(next.attached == jpeg)
  }

  @Test func aDeletedSetIsntCounted() async {
    let gone = FakeTarget("70708")
    gone.isGone = true
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start([gone], source: FakePictureSource(answers: ["70708": .success(jpeg)]))
    await backfill.waitUntilDone()
    #expect(backfill.phase == .finished(.init()))
  }

  @Test func noKeyStopsTheRunAtTheFirstSet() async {
    let targets = [FakeTarget("70708"), FakeTarget("75316")]
    let source = FakePictureSource(answers: [
      "70708": .failure(.notConfigured(feature: "Set catalog")),
      "75316": .success(jpeg),
    ])
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start(targets, source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .stopped(.init(), .needsKey))
    #expect(targets[1].attached == nil)
  }

  @Test func aBusyCatalogStopsTheRun() async {
    let targets = [FakeTarget("70708"), FakeTarget("75316"), FakeTarget("6038")]
    let source = FakePictureSource(answers: [
      "70708": .success(jpeg),
      "75316": .failure(.rateLimited),
      "6038": .success(jpeg),
    ])
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    backfill.start(targets, source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .stopped(.init(added: 1), .busy))
    #expect(targets[2].attached == nil)
  }

  @Test func stopKeepsWhatArrivedAndEndsTheRun() async {
    let targets = [FakeTarget("70708"), FakeTarget("75316")]
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    let source = FakePictureSource(answers: ["70708": .success(jpeg), "75316": .success(jpeg)]) { _ in
      await backfill.cancel()
    }
    backfill.start(targets, source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .stopped(.init(added: 1), .cancelled))
    #expect(targets[0].attached == jpeg)
    #expect(targets[1].attached == nil)
  }

  @Test func startingAgainWhileRunningDoesNothing() async {
    let target = FakeTarget("70708")
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: CatalogLookupMemo(defaults: nil))
    let source = FakePictureSource(answers: ["70708": .success(jpeg)])
    backfill.start([target], source: source)
    backfill.start([FakeTarget("75316"), FakeTarget("6038")], source: source)
    #expect(backfill.phase == .running(done: 0, total: 1))
    await backfill.waitUntilDone()
    #expect(backfill.phase == .finished(.init(added: 1)))
  }

  @Test func severalPicturesDownloadAtOnce() async {
    let numbers = ["70708", "75316", "6038", "21129", "10669", "40466"]
    let targets = numbers.map { FakeTarget($0) }
    let gauge = ConcurrencyGauge()
    let source = FakePictureSource(answers: Dictionary(uniqueKeysWithValues: numbers.map { ($0, Result<Data, ServiceError>.success(jpeg)) })) { _ in
      await gauge.enter()
      try? await Task.sleep(for: .milliseconds(50))
      await gauge.leave()
    }
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 3, memo: CatalogLookupMemo(defaults: nil))
    backfill.start(targets, source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .finished(.init(added: 6)))
    #expect(targets.allSatisfy { $0.attached == jpeg })
    let peak = await gauge.peak
    #expect(peak > 1)
    #expect(peak <= 3)
  }

  @Test func aStopKeepsPicturesStillDownloading() async {
    let targets = [FakeTarget("70708"), FakeTarget("75316")]
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 2, memo: CatalogLookupMemo(defaults: nil))
    let source = FakePictureSource(answers: [
      "70708": .failure(.rateLimited),
      "75316": .success(jpeg),
    ]) { number in
      // The good picture arrives after the busy answer.
      if number == "75316" { try? await Task.sleep(for: .milliseconds(50)) }
    }
    backfill.start(targets, source: source)
    await backfill.waitUntilDone()

    #expect(backfill.phase == .stopped(.init(added: 1), .busy))
    #expect(targets[1].attached == jpeg)
  }

  @Test func errorsThatWouldFailEverySetEndTheRun() {
    #expect(CatalogPictureBackfill.stopReason(for: ServiceError.notConfigured(feature: "Set catalog")) == .needsKey)
    #expect(CatalogPictureBackfill.stopReason(for: ServiceError.rateLimited) == .busy)
    #expect(CatalogPictureBackfill.stopReason(for: URLError(.notConnectedToInternet)) == .offline)
    #expect(CatalogPictureBackfill.stopReason(for: CancellationError()) == .cancelled)
    #expect(CatalogPictureBackfill.stopReason(for: ServiceError.notFound) == nil)
    #expect(CatalogPictureBackfill.stopReason(for: ServiceError.badResponse(statusCode: 500)) == nil)
    #expect(CatalogPictureBackfill.stopReason(for: URLError(.timedOut)) == nil)
  }

  @Test func messagesSayWhatHappened() {
    typealias Backfill = CatalogPictureBackfill
    #expect(Backfill.message(for: .idle) == nil)
    #expect(Backfill.message(for: .running(done: 3, total: 40)) == "Filling in sets: 3 of 40")
    #expect(Backfill.message(for: .finished(.init())) == "Every set with a number is already filled in.")
    #expect(Backfill.message(for: .finished(.init(added: 38, notFound: 1, failed: 2)))
      == "38 sets filled in. 1 set wasn't in the catalog. 2 sets couldn't be filled in.")
    #expect(Backfill.message(for: .stopped(.init(added: 1), .cancelled)) == "Stopped. 1 set filled in so far.")
    #expect(Backfill.message(for: .stopped(.init(), .needsKey)) == "Add your Rebrickable key to fill in sets.")
    #expect(Backfill.message(for: .stopped(.init(), .busy), service: "Brickset") == "Brickset is busy. Try again in a minute.")
  }

  @Test func aBricksetProblemStopsAnInstructionsOnlyFill() async throws {
    let fetcher = CatalogPictureFetcher(
      catalog: PictureCatalog(imageURLs: [:]),
      instructions: FailingInstructions(error: .rateLimited),
      http: ImageHTTPClient(body: Data())
    )
    do {
      _ = try await fetcher.fill(forSetNumber: "70708", needs: .instructions)
      Issue.record("The fill should have failed")
    } catch {
      #expect(error is CatalogPictureFetcher.InstructionsServiceError)
      #expect(CatalogPictureBackfill.stopReason(for: error) == .busy)
    }

    // A set Brickset simply doesn't have is still just not found.
    let missing = CatalogPictureFetcher(
      catalog: PictureCatalog(imageURLs: [:]),
      instructions: FailingInstructions(error: .notFound),
      http: ImageHTTPClient(body: Data())
    )
    await #expect(throws: ServiceError.notFound) {
      _ = try await missing.fill(forSetNumber: "70708", needs: .instructions)
    }
  }
}

// MARK: - Sets in the store

struct LegoSetPictureTests {
  private func makeContainer() throws -> ModelContainer {
    let schema = Schema([LegoSet.self, SetPhoto.self])
    return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  @Test func aCatalogPictureFillsTheGapUntilTheUserAddsAPhoto() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    context.insert(set)
    let pieces = SetPhoto(imageData: jpeg, caption: SetPictureRules.piecesCaption, dateTaken: .now)
    context.insert(pieces)
    pieces.legoSet = set
    #expect(set.needsCatalogPicture)
    #expect(set.coverPhoto?.role == .pieces)

    #expect(try set.attachCatalogPicture(jpeg))
    #expect(!context.hasChanges)
    #expect(!set.needsCatalogPicture)
    #expect(set.coverPhoto?.role == .catalog)

    let own = SetPhoto(imageData: jpeg, dateTaken: .distantPast)
    context.insert(own)
    own.legoSet = set
    #expect(set.coverPhoto === own)
  }

  @Test func aSetOutsideTheStoreTakesNoPicture() throws {
    // No context to save into, as for a set deleted before its picture arrived.
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    #expect(try !set.attachCatalogPicture(jpeg))
    #expect(set.photos?.isEmpty ?? true)
  }
}

// MARK: - Sets the catalogs had nothing for

/// A set that needs exactly what it's given, for the memo's rules.
private final nonisolated class NeedsTarget: CatalogPictureTarget, @unchecked Sendable {
  let setNumber: String
  var catalogNeeds: CatalogNeeds

  init(_ setNumber: String, needs: CatalogNeeds) {
    self.setNumber = setNumber
    catalogNeeds = needs
  }

  var needsCatalogPicture: Bool { catalogNeeds.contains(.picture) }
  func attachCatalogPicture(_ jpeg: Data) throws -> Bool { false }
}

/// Answers every lookup with the same fill.
private nonisolated struct FixedFillSource: SetPictureSource {
  let result: CatalogFill

  func picture(forSetNumber setNumber: String) async throws -> Data { throw ServiceError.notFound }
  func fill(forSetNumber setNumber: String, needs: CatalogNeeds) async throws -> CatalogFill { result }
}

struct CatalogLookupMemoTests {
  @Test func anInstructionsOnlyLookupKeepsTheRest() async {
    let memo = CatalogLookupMemo(defaults: nil)
    memo.record("70708-1", asked: .details, stillNeeds: .details)
    let target = NeedsTarget("70708-1", needs: [.details, .instructions])
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: memo)
    backfill.start([target], source: FixedFillSource(result: CatalogFill(booklets: [])), available: .all)
    await backfill.waitUntilDone()
    #expect(memo.isResting("70708-1"))
  }

  @Test func aPictureThatOnlyFailedToDownloadIsTriedAgain() async {
    let memo = CatalogLookupMemo(defaults: nil)
    let target = NeedsTarget("70708-1", needs: [.picture, .details])
    var fill = CatalogFill(details: CatalogSet(setNumber: "70708-1", name: "Hive Crawler", theme: "Galaxy Squad"))
    fill.pictureDownloadFailed = true
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: memo)
    backfill.start([target], source: FixedFillSource(result: fill), available: [.picture, .details])
    await backfill.waitUntilDone()
    #expect(!memo.restingNeeds("70708-1").contains(.picture))
  }

  @Test func aSetTheCatalogDidntHaveRestsForAMonth() async {
    let missing = FakeTarget("99999")
    let memo = CatalogLookupMemo(defaults: nil)
    let backfill = CatalogPictureBackfill(pace: .zero, maxConcurrent: 1, memo: memo)
    #expect(backfill.missingCount(in: [missing]) == 1)

    backfill.start([missing], source: FakePictureSource())
    await backfill.waitUntilDone()
    #expect(backfill.phase == .finished(.init(notFound: 1)))

    // Not counted, and a new run doesn't ask again.
    #expect(backfill.missingCount(in: [missing]) == 0)
    #expect(memo.restingCount(in: [missing], available: .picture) == 1)
    backfill.start([missing], source: FakePictureSource())
    #expect(backfill.phase == .running(done: 0, total: 0))
    await backfill.waitUntilDone()

    let nextMonth = Date.now + 31 * 24 * 60 * 60
    #expect(!memo.isResting("99999", now: nextMonth))
    #expect(memo.isResting(" 99999 "))
  }

  @Test func aSetThatGotWhatItNeededIsForgotten() {
    let memo = CatalogLookupMemo(defaults: nil)
    memo.record("70708-1", asked: .details, stillNeeds: .details)
    #expect(memo.isResting("70708-1"))
    memo.record("70708-1", asked: .details, stillNeeds: [])
    #expect(!memo.isResting("70708-1"))
    // Instructions alone don't make a set rest; they keep their own date.
    memo.record("6038-1", asked: .instructions, stillNeeds: .instructions)
    #expect(!memo.isResting("6038-1"))
  }

  @Test func onlyTheKindTheCatalogLackedRests() {
    let memo = CatalogLookupMemo(defaults: nil)
    // No piece count, while the set had its own photo.
    memo.record("70708-1", asked: .details, stillNeeds: .details)
    let photoDeleted = NeedsTarget("70708-1", needs: [.picture, .details])
    #expect(memo.lookupNeeds(for: photoDeleted, available: .all) == .picture)
    // A later picture lookup leaves the details' rest alone.
    memo.record("70708-1", asked: .picture, stillNeeds: [])
    #expect(memo.restingNeeds("70708-1") == .details)
  }

  @Test func aRestingSetIsStillLookedUpForInstructions() {
    let memo = CatalogLookupMemo(defaults: nil)
    let target = NeedsTarget("70708-1", needs: [.details, .instructions])
    memo.record("70708-1", asked: [.picture, .details], stillNeeds: .details)
    #expect(memo.lookupNeeds(for: target, available: .all) == .instructions)
    #expect(memo.lookupNeeds(for: target, available: [.picture, .details]).isEmpty)
  }

  @Test func theMemoIsKeptBetweenLaunches() throws {
    let suite = "CatalogLookupMemoTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    CatalogLookupMemo(defaults: defaults).record("70708-1", asked: .picture, stillNeeds: .picture)
    #expect(CatalogLookupMemo(defaults: defaults).isResting("70708-1"))
  }
}

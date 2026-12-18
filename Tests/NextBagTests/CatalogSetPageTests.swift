import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

// MARK: - Fakes

/// A catalog that is never asked anything: the page already has the set.
private nonisolated struct UnusedCatalog: PartialSetCatalog {
  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

/// Answers every download with the same picture, or fails, and counts requests.
private final nonisolated class PictureHTTPClient: HTTPClient, @unchecked Sendable {
  let status: Int
  let body: Data
  private let lock = NSLock()
  private var recorded: [URLRequest] = []
  /// Runs while a download is in flight, as the person could edit meanwhile.
  let during: (@MainActor () -> Void)?

  init(status: Int = 200, body: Data, during: (@MainActor () -> Void)? = nil) {
    self.status = status
    self.body = body
    self.during = during
  }

  var requests: [URLRequest] { lock.withLock { recorded } }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    lock.withLock { recorded.append(request) }
    if let during { await during() }
    if let error = ServiceError(httpStatus: status) { throw error }
    return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
  }
}

/// Stands in for the set just added. Main-actor isolated, like the protocol.
private final class AddedSet: CatalogPictureTarget {
  var isGone = false
  var setNumber: String
  var hasPicture: Bool
  var saveFails = false
  private(set) var attached: Data?

  init(_ setNumber: String, hasPicture: Bool = false) {
    self.setNumber = setNumber
    self.hasPicture = hasPicture
  }

  var needsCatalogPicture: Bool { !hasPicture && SetPictureRules.hasCatalogNumber(setNumber) }

  func attachCatalogPicture(_ jpeg: Data) throws -> Bool {
    if saveFails { throw CocoaError(.fileWriteOutOfSpace) }
    attached = jpeg
    hasPicture = true
    return true
  }
}

private let pictureURL = URL(string: "https://cdn.rebrickable.com/media/sets/75316-1.jpg")!
private let starfighter = CatalogSet(
  setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", year: 2021, pieceCount: 544, imageURL: pictureURL
)

/// A download that answers with a small picture.
private func pictureClient(status: Int = 200, during: (@MainActor () -> Void)? = nil) -> PictureHTTPClient {
  PictureHTTPClient(status: status, body: TestImages.png(width: 40, height: 30), during: during)
}

private func fetcher(_ http: PictureHTTPClient) -> CatalogPictureFetcher {
  CatalogPictureFetcher(catalog: UnusedCatalog(), http: http)
}

// MARK: - Knowing a set is already owned

struct SameSetMatchingTests {
  @Test func catalogSuffixesAndCaseDontMatter() {
    #expect(OwnedSetMatcher.isSameSet("75316", "75316-1"))
    #expect(OwnedSetMatcher.isSameSet(" 75316-1 ", "75316"))
    #expect(OwnedSetMatcher.isSameSet("abc-1", "ABC"))
    #expect(!OwnedSetMatcher.isSameSet("75316", "75317-1"))
  }

  @Test func aSetWithoutANumberIsNeverTakenForACatalogSet() {
    #expect(!OwnedSetMatcher.isSameSet("", ""))
    #expect(!OwnedSetMatcher.isSameSet("", "75316-1"))
    #expect(!OwnedSetMatcher.isSameSet("  ", "-1"))
  }

  @Test func findsTheFirstCopyWithTheSameNumber() {
    let owned = [("Mixels", ""), ("Starfighter", "75316"), ("Second copy", "75316-1")]
    let match = OwnedSetMatcher.firstMatch(for: "75316-1", in: owned) { $0.1 }
    #expect(match?.0 == "Starfighter")
    #expect(OwnedSetMatcher.firstMatch(for: "10230-1", in: owned) { $0.1 }?.0 == nil)
  }
}

// MARK: - The add form

struct SetEditorModeTests {
  @Test func aPrefilledAddOpensWithTheCatalogDetails() {
    let draft = SetDetailsDraft(starfighter, existingThemes: ["star wars"])
    let mode = SetEditorView.Mode.addPrefilled(draft)
    #expect(mode.openingDraft == draft)
    #expect(mode.openingDraft.setNumber == "75316")
    #expect(mode.openingDraft.theme == "star wars")
    #expect(mode.isAdding)
    // The page already knows the set, so the form doesn't offer a photo lookup.
    #expect(!mode.offersPhotoLookup)
  }

  @Test func aBlankAddOpensEmptyAndOffersAPhotoLookup() {
    let mode = SetEditorView.Mode.add
    #expect(mode.openingDraft == SetDetailsDraft())
    #expect(mode.isAdding)
    #expect(mode.offersPhotoLookup)
  }

  @Test func gotItOpensWithTheWishlistSetAsANewBuild() throws {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let item = WishlistItem(starfighter)
    container.mainContext.insert(item)
    let move = WishlistMove(item, existingThemes: ["star wars"])
    let mode = SetEditorView.Mode.moveFromWishlist(move)
    #expect(mode.openingDraft == SetDetailsDraft(starfighter, existingThemes: ["star wars"], kind: .newBuild))
    #expect(mode.isAdding)
    #expect(!mode.offersPhotoLookup)
    #expect(mode.wishlistMove?.id == move.id)
    #expect(SetEditorView.Mode.addPrefilled(move.draft).wishlistMove == nil)
  }

  @Test func editingOpensWithTheSetsDetails() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars", pieceCount: 544)
    let mode = SetEditorView.Mode.edit(set)
    #expect(mode.openingDraft == SetDetailsDraft(set))
    #expect(!mode.isAdding)
    #expect(!mode.offersPhotoLookup)
  }
}

// MARK: - The read-only parts list

struct PartsListTotalTests {
  @Test func countsEveryPieceOnceEvenWhenTheCatalogListsAPartTwice() {
    let parts = [
      CatalogPart(partNumber: "3001", name: "Brick 2 x 4", color: "Red", quantity: 3, kind: .brick),
      CatalogPart(partNumber: "3001", name: "Brick 2 x 4", color: "Red", quantity: 2, kind: .brick),
      CatalogPart(partNumber: "973pr1", name: "Torso", color: "White", quantity: 1, kind: .printed),
    ]
    #expect(PartsListRules.totalPieces(in: parts) == parts.reduce(0) { $0 + $1.quantity })
    #expect(PartsListRules.totalPieces(in: parts) == PartsListRules.merged(parts).reduce(0) { $0 + $1.quantity })
    #expect(PartsListRules.totalPieces(in: []) == 0)
  }
}

// MARK: - The picture for a set added from its page

struct CatalogSetPictureTests {
  @Test func downloadsTheSetsOwnPictureWithoutAnotherLookup() async throws {
    let http = pictureClient()
    let data = try await fetcher(http).picture(for: starfighter)
    _ = try #require(TestImages.pixelSize(of: data))
    #expect(http.requests.map(\.url) == [pictureURL])
  }

  @Test func aCatalogSetWithoutAPictureIsNotFound() async {
    let bare = CatalogSet(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars")
    let http = pictureClient()
    await #expect(throws: ServiceError.notFound) { try await fetcher(http).picture(for: bare) }
    #expect(http.requests.isEmpty)
  }

  @Test func givesTheAddedSetItsPicture() async {
    let added = AddedSet("75316")
    #expect(await CatalogSetPicture.attach(starfighter, to: added, using: fetcher(pictureClient())))
    #expect(added.attached != nil)
  }

  @Test func skipsASetWhoseNumberWasChangedInTheForm() async {
    let added = AddedSet("75317")
    let http = pictureClient()
    #expect(await !CatalogSetPicture.attach(starfighter, to: added, using: fetcher(http)))
    #expect(added.attached == nil)
    #expect(http.requests.isEmpty)
  }

  @Test func skipsASetRenumberedWhileThePictureDownloaded() async {
    let added = AddedSet("75316")
    let http = pictureClient(during: { added.setNumber = "10230" })
    #expect(await !CatalogSetPicture.attach(starfighter, to: added, using: fetcher(http)))
    #expect(added.attached == nil)
  }

  /// A wishlist entry moved by Got It while its picture downloaded.
  @Test func skipsATargetDeletedWhileThePictureDownloaded() async {
    let added = AddedSet("75316")
    let http = pictureClient(during: { added.isGone = true })
    #expect(await !CatalogSetPicture.attach(starfighter, to: added, using: fetcher(http)))
    #expect(added.attached == nil)
  }

  @Test func keepsAPhotoTheSetAlreadyHas() async {
    let added = AddedSet("75316", hasPicture: true)
    let http = pictureClient()
    #expect(await !CatalogSetPicture.attach(starfighter, to: added, using: fetcher(http)))
    #expect(http.requests.isEmpty)
  }

  @Test func aFailedDownloadOrSaveLeavesTheSetAsItIs() async {
    let offline = AddedSet("75316")
    #expect(await !CatalogSetPicture.attach(starfighter, to: offline, using: fetcher(pictureClient(status: 503))))
    #expect(offline.attached == nil)

    let full = AddedSet("75316")
    full.saveFails = true
    #expect(await !CatalogSetPicture.attach(starfighter, to: full, using: fetcher(pictureClient())))
    #expect(full.attached == nil)
  }
}

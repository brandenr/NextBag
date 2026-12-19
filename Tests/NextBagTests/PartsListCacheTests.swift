import Foundation
import Testing
@testable import NextBagKit

/// Counts parts-list requests and answers from fixed lists.
private final nonisolated class CountingCatalog: PartialSetCatalog, @unchecked Sendable {
  private let lock = NSLock()
  private var asked: [String] = []
  let partsBySet: [String: [CatalogPart]]
  var failure: ServiceError?

  init(partsBySet: [String: [CatalogPart]], failure: ServiceError? = nil) {
    self.partsBySet = partsBySet
    self.failure = failure
  }

  var requests: [String] { lock.withLock { asked } }

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    lock.withLock { asked.append(setNumber) }
    if let failure { throw failure }
    guard let parts = partsBySet[setNumber] else { throw ServiceError.notFound }
    return parts
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }
}

/// A clock the test moves by hand.
private final nonisolated class TestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var current = Date(timeIntervalSince1970: 1_800_000_000)
  var now: Date { lock.withLock { current } }
  func advance(days: Double) { lock.withLock { current += days * 24 * 60 * 60 } }
}

private func brick(_ number: String) -> CatalogPart {
  CatalogPart(partNumber: number, name: "Brick \(number)", color: "Red", quantity: 2, kind: .brick, colorHex: "C91A09")
}

private func temporaryFolder() -> URL {
  FileManager.default.temporaryDirectory.appending(path: "PartsListCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
}

struct PartsListCacheTests {
  @Test func aSavedListIsReadBackByAnotherCacheForTheSameSet() async {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    await PartsListCache(directory: folder).save([brick("3001")], setNumber: "75316")

    let reopened = PartsListCache(directory: folder)
    #expect(await reopened.lookup(setNumber: "75316-1") == .parts([brick("3001")]))
    #expect(await reopened.lookup(setNumber: "75316-2") == nil)
  }

  @Test func savedListsExpireAfterAMonth() async {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let clock = TestClock()
    let cache = PartsListCache(directory: folder, now: { clock.now })
    await cache.save([brick("3001")], setNumber: "6038")

    clock.advance(days: 29)
    #expect(await cache.lookup(setNumber: "6038") == .parts([brick("3001")]))
    clock.advance(days: 2)
    #expect(await cache.lookup(setNumber: "6038") == nil)
  }

  @Test func noListOrAnEmptyListIsKeptForADay() async {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let clock = TestClock()
    let cache = PartsListCache(directory: folder, now: { clock.now })
    await cache.save(nil, setNumber: "6038")
    await cache.save([], setNumber: "6039")

    clock.advance(days: 0.9)
    #expect(await cache.lookup(setNumber: "6038") == .noList)
    #expect(await cache.lookup(setNumber: "6039") == .parts([]))
    clock.advance(days: 0.2)
    #expect(await cache.lookup(setNumber: "6038") == nil)
    #expect(await cache.lookup(setNumber: "6039") == nil)
  }

  @Test func removeAllForgetsEverything() async {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = PartsListCache(directory: folder)
    await cache.save([brick("3001")], setNumber: "75316")
    await cache.removeAll()
    #expect(await cache.lookup(setNumber: "75316") == nil)
    #expect(await PartsListCache(directory: folder).lookup(setNumber: "75316") == nil)
  }

  @Test(arguments: [
    ("75316", "75316-1"), ("75316-1", "75316-1"), (" 75316-2 ", "75316-2"), ("Mixels", "mixels-1"),
  ])
  func keysNameOneCatalogSet(number: String, key: String) {
    #expect(PartsListCache.key(for: number) == key)
  }

  @Test(arguments: ["", "  ", "75316/1", "a b"])
  func numbersNoSetHasGetNoKey(number: String) {
    #expect(PartsListCache.key(for: number) == nil)
  }
}

struct CachedPartsCatalogTests {
  @Test func eachSetsListIsFetchedOnce() async throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let base = CountingCatalog(partsBySet: ["75316": [brick("3001")], "75316-1": [brick("3020")]])
    let catalog = CachedPartsCatalog(base: base, cache: PartsListCache(directory: folder), fetchInterval: .zero)

    #expect(try await catalog.parts(inSet: "75316") == [brick("3001")])
    #expect(try await catalog.parts(inSet: "75316-1") == [brick("3001")])
    #expect(base.requests == ["75316"])
  }

  @Test func aSetWithNoListIsRememberedButFailuresAreNot() async throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = PartsListCache(directory: folder)
    let base = CountingCatalog(partsBySet: [:])
    let catalog = CachedPartsCatalog(base: base, cache: cache, fetchInterval: .zero)

    for _ in 0..<2 {
      await #expect(throws: ServiceError.notFound) { try await catalog.parts(inSet: "Mixels") }
    }
    #expect(base.requests == ["Mixels"])

    let busy = CountingCatalog(partsBySet: [:], failure: .rateLimited)
    let busyCatalog = CachedPartsCatalog(base: busy, cache: cache, fetchInterval: .zero)
    for _ in 0..<2 {
      await #expect(throws: ServiceError.rateLimited) { try await busyCatalog.parts(inSet: "10497") }
    }
    #expect(busy.requests == ["10497", "10497"])

    // A number no catalog set has isn't asked about.
    await #expect(throws: ServiceError.notFound) { try await catalog.parts(inSet: "my set") }
    #expect(base.requests == ["Mixels"])
  }

  @Test func fetchesAreSpacedApart() async throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let base = CountingCatalog(partsBySet: ["1": [], "2": [], "3": []])
    let catalog = CachedPartsCatalog(base: base, cache: PartsListCache(directory: folder), fetchInterval: .milliseconds(150))
    let clock = ContinuousClock()

    let fetching = clock.now
    for number in ["1", "2", "3"] { _ = try await catalog.parts(inSet: number) }
    #expect(fetching.duration(to: clock.now) >= .milliseconds(300))

    for number in ["1", "2", "3"] { _ = try await catalog.parts(inSet: number) }
    #expect(base.requests == ["1", "2", "3"])
  }
}

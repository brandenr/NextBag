import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

/// A catalog whose search answers from a table, records every query and can
/// hold one query's answer back until the test releases it.
private nonisolated final class SearchCatalog: SetCatalog, @unchecked Sendable {
  private let lock = NSLock()
  private var recorded: [CatalogQuery] = []
  private var answered = 0
  private var held: CheckedContinuation<Void, Never>?
  private let pages: @Sendable (CatalogQuery) -> CatalogPage
  /// Queries with these words wait for `release()`, even when cancelled, as
  /// a slow network answer would.
  private let holdText: String?

  init(holding holdText: String? = nil, pages: @escaping @Sendable (CatalogQuery) -> CatalogPage) {
    self.holdText = holdText
    self.pages = pages
  }

  var queries: [CatalogQuery] { lock.withLock { recorded } }

  /// Waits until this many searches have answered.
  func waitForAnswers(_ count: Int) async {
    while lock.withLock({ answered }) < count { await Task.yield() }
  }

  func set(number: String) async throws -> CatalogSet { throw ServiceError.notFound }
  func parts(inSet setNumber: String) async throws -> [CatalogPart] { [] }
  func minifigures(inSet setNumber: String) async throws -> [CatalogMinifigure] { [] }
  func sets(containingPart partNumber: String) async throws -> [CatalogSet] { [] }

  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage {
    lock.withLock { recorded.append(query) }
    if query.searchText == holdText {
      await withCheckedContinuation { continuation in
        lock.withLock { held = continuation }
      }
    }
    defer { lock.withLock { answered += 1 } }
    return pages(query)
  }

  func themes() async throws -> [CatalogTheme] {
    [CatalogTheme(id: 158, name: "Star Wars")]
  }

  /// Lets the held query answer.
  func release() async {
    while true {
      if let continuation = lock.withLock({ () -> CheckedContinuation<Void, Never>? in
        defer { held = nil }
        return held
      }) {
        continuation.resume()
        return
      }
      await Task.yield()
    }
  }
}

private nonisolated func set(_ number: String, _ name: String) -> CatalogSet {
  CatalogSet(setNumber: number, name: name, theme: "Star Wars", year: 2024, pieceCount: 100)
}

/// One page holding sets named after the query's words.
private nonisolated func echo(_ query: CatalogQuery) -> CatalogPage {
  CatalogPage(sets: [set("\(query.searchText)-1", query.searchText)], totalCount: 1, hasMore: false)
}

struct CatalogSearchModelTests {
  @Test func waitsForTypingToPauseAndSearchesOnlyTheLastWords() async {
    let catalog = SearchCatalog(pages: echo)
    let model = CatalogSearchModel(pause: .milliseconds(200))

    model.text = "fal"
    model.search(in: catalog)
    model.text = "falcon"
    model.search(in: catalog)
    #expect(model.phase == .searching)
    await model.waitForSearch()

    #expect(catalog.queries.map(\.searchText) == ["falcon"])
    #expect(model.results.map(\.name) == ["falcon"])
    #expect(model.phase == .finished)
  }

  @Test func aSlowAnswerToOlderWordsNeverReplacesNewerResults() async throws {
    let catalog = SearchCatalog(holding: "old", pages: echo)
    let model = CatalogSearchModel(pause: .zero)

    model.text = "old"
    model.search(in: catalog, waiting: false)
    while catalog.queries.isEmpty { await Task.yield() }
    model.text = "new"
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()
    await catalog.release()
    await catalog.waitForAnswers(2)
    // Gives the old search's task its turn on the main actor.
    try await Task.sleep(for: .milliseconds(50))

    #expect(catalog.queries.map(\.searchText) == ["old", "new"])
    #expect(model.results.map(\.name) == ["new"])
    #expect(model.phase == .finished)
  }

  @Test func clearingTheWordsGoesBackToIdleWithoutAsking() async {
    let catalog = SearchCatalog(pages: echo)
    let model = CatalogSearchModel(pause: .zero)

    model.text = "falcon"
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()
    model.text = "  "
    model.search(in: catalog)

    #expect(model.phase == .idle)
    #expect(model.results.isEmpty)
    #expect(catalog.queries.count == 1)
  }

  @Test func aThemeAloneBrowsesIt() async {
    let catalog = SearchCatalog(pages: echo)
    let model = CatalogSearchModel(pause: .zero)
    await model.loadThemes(from: catalog)

    model.theme = model.themes.first
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()

    #expect(catalog.queries == [CatalogQuery(theme: CatalogTheme(id: 158, name: "Star Wars"))])
  }

  @Test func loadsLaterPagesWithoutRepeatsAndStopsAtTheLast() async {
    let catalog = SearchCatalog { query in
      switch query.page {
      case 1: CatalogPage(sets: [set("1-1", "A"), set("2-1", "B")], totalCount: 3, hasMore: true)
      default: CatalogPage(sets: [set("2-1", "B"), set("3-1", "C")], totalCount: 3, hasMore: false)
      }
    }
    let model = CatalogSearchModel(pause: .zero)

    model.text = "x"
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()
    #expect(model.canLoadMore)
    model.loadMore(from: catalog)
    #expect(model.isLoadingMore)
    await model.waitForSearch()
    model.loadMore(from: catalog)
    await model.waitForSearch()

    #expect(model.results.map(\.name) == ["A", "B", "C"])
    #expect(model.totalCount == 3)
    #expect(!model.canLoadMore)
    #expect(!model.isLoadingMore)
    #expect(catalog.queries.map(\.page) == [1, 2])
  }

  @Test func aPageWithNothingNewMovesOnToTheNext() async {
    let catalog = SearchCatalog { query in
      switch query.page {
      case 1: CatalogPage(sets: [set("1-1", "A")], totalCount: 2, hasMore: true)
      case 2: CatalogPage(sets: [set("1-1", "A")], totalCount: 2, hasMore: true)
      default: CatalogPage(sets: [set("2-1", "B")], totalCount: 2, hasMore: false)
      }
    }
    let model = CatalogSearchModel(pause: .zero)

    model.text = "x"
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()
    model.loadMore(from: catalog)
    await model.waitForSearch()

    #expect(model.results.map(\.name) == ["A", "B"])
    #expect(catalog.queries.map(\.page) == [1, 2, 3])
    #expect(!model.canLoadMore)
  }

  @Test func anEmptyPageWithMoreBehindItKeepsGoing() async {
    let catalog = SearchCatalog { query in
      switch query.page {
      case 1: CatalogPage(sets: [], totalCount: 1, hasMore: true)
      default: CatalogPage(sets: [set("1-1", "A")], totalCount: 1, hasMore: false)
      }
    }
    let model = CatalogSearchModel(pause: .zero)

    model.text = "x"
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()

    #expect(model.results.map(\.name) == ["A"])
    #expect(catalog.queries.map(\.page) == [1, 2])
  }

  @Test func afterSeveralPagesWithNothingNewItCanStillLoadMore() async {
    let catalog = SearchCatalog { _ in
      CatalogPage(sets: [set("1-1", "A")], totalCount: 9, hasMore: true)
    }
    let model = CatalogSearchModel(pause: .zero)

    model.text = "x"
    model.search(in: catalog, waiting: false)
    await model.waitForSearch()
    model.loadMore(from: catalog)
    await model.waitForSearch()

    // One page, then a bounded run of three that added nothing.
    #expect(catalog.queries.map(\.page) == [1, 2, 3, 4])
    #expect(model.canLoadMore)
    model.loadMore(from: catalog)
    await model.waitForSearch()
    #expect(catalog.queries.map(\.page).last == 7)
  }

  @Test func aSearchThatWorksAfterAFailureClearsTheMessage() async {
    let model = CatalogSearchModel(pause: .zero)
    model.text = "falcon"
    model.search(in: AppServices.unconfigured.catalog, waiting: false)
    await model.waitForSearch()
    #expect(model.needsCatalogKey)

    model.search(in: SearchCatalog(pages: echo), waiting: false)
    await model.waitForSearch()

    #expect(!model.needsCatalogKey)
    #expect(model.message == nil)
    #expect(model.results.map(\.name) == ["falcon"])
  }

  @Test func closingMidSearchLetsTheScreenSearchAgain() async {
    let catalog = SearchCatalog(pages: echo)
    let model = CatalogSearchModel(pause: .seconds(5))

    model.text = "falcon"
    model.search(in: catalog)
    model.cancel()

    #expect(model.phase == .idle)
    #expect(catalog.queries.isEmpty)
  }

  @Test func returnDoesNotRepeatASearchThatIsShowing() async {
    let catalog = SearchCatalog(pages: echo)
    let model = CatalogSearchModel(pause: .zero)

    model.text = "falcon"
    model.searchNow(in: catalog)
    await model.waitForSearch()
    model.searchNow(in: catalog)
    await model.waitForSearch()

    #expect(catalog.queries.count == 1)
  }

  @Test func marksOwnedSetsWhateverTheVariantSuffix() {
    let model = CatalogSearchModel()
    model.setOwned(["75316", " 10230 ", "", "Mixels"])

    #expect(model.isOwned(set("75316-1", "Mandalorian Starfighter")))
    #expect(model.isOwned(set("10230-1", "Mini Modulars")))
    #expect(!model.isOwned(set("75317-1", "Another")))
  }

  @Test func withoutAKeyTheSearchAsksForOne() async {
    let model = CatalogSearchModel(pause: .zero)

    model.text = "falcon"
    model.search(in: AppServices.unconfigured.catalog, waiting: false)
    await model.waitForSearch()

    #expect(model.needsCatalogKey)
    #expect(model.message != nil)
    #expect(model.results.isEmpty)
    #expect(model.phase == .finished)
  }
}

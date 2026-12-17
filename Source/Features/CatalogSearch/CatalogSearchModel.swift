import Foundation
import NextBagKit
import Observation
import os

/// Runs "look up any LEGO set" for `CatalogSearchView`: waits for typing to
/// pause, drops a search that a newer one replaced, loads more as the list
/// scrolls, and marks the sets already in the collection.
@Observable
final class CatalogSearchModel {
  enum Phase: Equatable { case idle, searching, finished }

  /// The words or set number typed.
  var text = ""
  /// The theme to browse or narrow to; nil searches every theme.
  var theme: CatalogTheme?
  private(set) var phase = Phase.idle
  /// Matching sets loaded so far, in the catalog's order.
  private(set) var results: [CatalogSet] = []
  /// How many sets match across every page.
  private(set) var totalCount = 0
  /// A later page has more matches.
  private(set) var canLoadMore = false
  private(set) var isLoadingMore = false
  /// The top-level themes to narrow by, once loaded.
  private(set) var themes: [CatalogTheme] = []
  /// What went wrong, worded for the screen.
  private(set) var message: String?
  /// The search needs a Rebrickable key that isn't there or isn't accepted.
  private(set) var needsCatalogKey = false
  /// The collection's set numbers, cleaned the way catalog numbers are.
  private var ownedNumbers: Set<String> = []

  /// How long typing must pause before a search starts, so a fast typist
  /// doesn't spend Rebrickable's request allowance on every letter.
  @ObservationIgnored private let pause: Duration
  /// The search or page load running now. Only one runs at a time.
  @ObservationIgnored private var task: Task<Void, Never>?
  /// Counts searches, so one that a newer search replaced stops writing.
  @ObservationIgnored private var generation = 0
  /// What the shown results answer, for loading their next page.
  @ObservationIgnored private var activeQuery: CatalogQuery?

  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Catalog")

  init(pause: Duration = .milliseconds(400)) {
    self.pause = pause
  }

  /// The current words and theme as a first-page query.
  var query: CatalogQuery { CatalogQuery(text: text, theme: theme) }

  /// Remembers which set numbers the collection has.
  func setOwned(_ setNumbers: some Sequence<String>) {
    ownedNumbers = Set(setNumbers.map(OwnedSetMatcher.normalized).filter { !$0.isEmpty })
  }

  /// Whether the collection has this set, matching "75316" to "75316-1".
  func isOwned(_ set: CatalogSet) -> Bool {
    ownedNumbers.contains(OwnedSetMatcher.normalized(set.setNumber))
  }

  /// Searches at once, as when Return is pressed, unless the results shown
  /// already answer the current words and theme.
  func searchNow(in catalog: any SetCatalog) {
    let shown = activeQuery.map { CatalogQuery(text: $0.text, theme: $0.theme) }
    if phase == .finished, message == nil, shown == query { return }
    search(in: catalog, waiting: false)
  }

  /// Searches for the current words and theme, after a pause unless
  /// `waiting` is false. Earlier results go at once and the earlier search
  /// stops, so its sets never show under newer words.
  func search(in catalog: any SetCatalog, waiting: Bool = true) {
    let ticket = restart()
    let query = query
    guard !query.isEmpty else {
      phase = .idle
      return
    }
    phase = .searching
    activeQuery = query
    let delay = waiting ? pause : .zero
    task = Task {
      do {
        try await Task.sleep(for: delay)
      } catch {
        return // Replaced by newer typing while waiting.
      }
      await load(query, from: catalog, ticket: ticket)
    }
  }

  /// Loads the next page of the shown results. Called as the last row shows.
  func loadMore(from catalog: any SetCatalog) {
    guard phase == .finished, canLoadMore, !isLoadingMore, var query = activeQuery else { return }
    query.page += 1
    isLoadingMore = true
    let ticket = generation
    task = Task {
      await load(query, from: catalog, ticket: ticket)
    }
  }

  /// Stops any search, as the screen closes. A search cut short leaves the
  /// screen as if it never started, so coming back searches again.
  func cancel() {
    task?.cancel()
    generation += 1
    isLoadingMore = false
    if phase == .searching {
      phase = .idle
      activeQuery = nil
    }
  }

  /// Waits for the running search or page load. For tests.
  func waitForSearch() async {
    await task?.value
  }

  /// Loads the theme list once, for the theme filter. Without it the filter
  /// stays off and search still works, so a failure is only logged.
  func loadThemes(from catalog: any SetCatalog) async {
    guard themes.isEmpty else { return }
    do {
      themes = try await catalog.themes()
    } catch {
      guard ServiceFailure(error) != .cancelled else { return }
      Self.logger.error("Catalog themes didn't load: \(error.localizedDescription, privacy: .public)")
    }
  }

  // MARK: Steps

  /// Loads a page and adds its new sets. A page that adds nothing new
  /// (pages can overlap when the catalog changes between them) is skipped
  /// for the next, a few at most, since no new row would show to ask for it.
  private func load(_ query: CatalogQuery, from catalog: any SetCatalog, ticket: Int) async {
    defer {
      if ticket == generation {
        isLoadingMore = false
        phase = .finished
      }
    }
    var query = query
    do {
      for attempt in 1...3 {
        let page = try await catalog.searchSets(query)
        guard isCurrent(ticket) else { return }
        var seen = Set(results.map(\.setNumber))
        let added = page.sets.filter { seen.insert($0.setNumber).inserted }
        results += added
        totalCount = page.totalCount
        // Follows Rebrickable's word, even after an empty page, so a later
        // page with matches is still reached.
        canLoadMore = page.hasMore
        activeQuery = query
        message = nil
        needsCatalogKey = false
        guard added.isEmpty, canLoadMore, attempt < 3 else { return }
        query.page += 1
      }
    } catch {
      guard isCurrent(ticket) else { return }
      let failure = ServiceFailure(error)
      guard failure != .cancelled else { return }
      needsCatalogKey = failure == .needsKey
      message = Self.describe(failure)
    }
  }

  /// What a failed search means, in the screen's words.
  nonisolated static func describe(_ failure: ServiceFailure) -> String {
    switch failure {
    case .offline, .unreachable:
      String(localized: "Couldn't reach Rebrickable. Check your connection and try again.")
    case .needsKey:
      String(localized: "Add or check your Rebrickable key in Settings to search the catalog.")
    case .busy:
      String(localized: "Rebrickable is busy. Try again in a minute.")
    case .cancelled, .notFound, .other:
      String(localized: "The search didn't work this time. Try again.")
    }
  }

  /// Starts over for a new search: stops the old one and clears its results.
  private func restart() -> Int {
    task?.cancel()
    generation += 1
    results = []
    totalCount = 0
    canLoadMore = false
    isLoadingMore = false
    message = nil
    needsCatalogKey = false
    activeQuery = nil
    return generation
  }

  private func isCurrent(_ ticket: Int) -> Bool {
    ticket == generation && !Task.isCancelled
  }
}

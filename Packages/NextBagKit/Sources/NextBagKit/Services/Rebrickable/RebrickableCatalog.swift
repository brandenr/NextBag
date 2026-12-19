import Foundation

/// Set details, parts lists, catalog search and "which sets contain this part" from
/// Rebrickable's API (v3), which needs a free API key from a Rebrickable
/// account. An actor, so the theme cache is shared safely. Calls can still
/// interleave at each request, so callers that need to stay within
/// Rebrickable's rate limit make their calls one after another (as
/// `SetFinder` does); a 429 is retried a couple of times.
actor RebrickableCatalog: SetCatalog {
  private let apiKey: String
  private let http: any HTTPClient
  private let baseURL = URL(string: "https://rebrickable.com/api/v3/lego/")!
  /// How many colors of a part to look through for sets. A part's most used
  /// colors cover nearly all of its sets.
  private let colorsPerPart: Int
  /// Pause before retrying a rate-limited request. Tests set it to zero.
  private let retryDelay: Duration
  /// Sets on one page of search results. Small, so each page comes back
  /// quickly; scrolling asks for the next.
  private let searchPageSize = 40
  /// Every theme, loaded once and shared by theme naming and the search's
  /// theme list. Callers that ask while it loads share the same request.
  private var themesTask: Task<[RBTheme], any Error>?
  private var themeNames: [Int: String]?
  private var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
  }

  init(apiKey: String, http: any HTTPClient, colorsPerPart: Int = 2, retryDelay: Duration = .seconds(2)) {
    self.apiKey = apiKey
    self.http = http
    self.colorsPerPart = colorsPerPart
    self.retryDelay = retryDelay
  }

  // MARK: SetCatalog

  func set(number: String) async throws -> CatalogSet {
    let trimmed = number.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("/") else { throw ServiceError.notFound }
    // Rebrickable numbers carry a variant suffix; most people type the box number.
    let attempts = trimmed.contains("-") ? [trimmed] : ["\(trimmed)-1", trimmed]
    for attempt in attempts {
      do {
        let set: RBSet = try await get("sets/\(attempt)/")
        return try await catalogSet(set)
      } catch ServiceError.notFound {
        continue
      }
    }
    throw ServiceError.notFound
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    let number = setNumber.contains("-") ? setNumber : "\(setNumber)-1"
    // Minifigure parts (heads, torsos, hair) are left out unless asked for.
    let lines: [RBSetPart] = try await allPages(
      "sets/\(number)/parts/",
      maxPages: 5,
      query: [URLQueryItem(name: "inc_minifig_parts", value: "1")]
    )
    let parts = lines.filter { !$0.isSpare }.map { line in
      CatalogPart(
        partNumber: line.part.partNum,
        name: line.part.name,
        color: line.color?.name,
        quantity: line.quantity,
        kind: Self.kind(ofPartNamed: line.part.name, printOf: line.part.printOf),
        imageURL: line.part.partImgUrl.flatMap(URL.init(string:)),
        colorHex: line.color?.rgb,
        isTransparent: line.color?.isTrans ?? false
      )
    }
    return Self.combiningRepeats(parts)
  }

  /// A part in one color can come twice, loose and in a minifigure; one
  /// line each, with the quantities added, keeps the list's lines unique.
  static func combiningRepeats(_ parts: [CatalogPart]) -> [CatalogPart] {
    var index: [String: Int] = [:]
    var result: [CatalogPart] = []
    for part in parts {
      let key = "\(part.partNumber)\t\(part.color ?? "")"
      if let existing = index[key] {
        result[existing].quantity += part.quantity
      } else {
        index[key] = result.count
        result.append(part)
      }
    }
    return result
  }

  func minifigures(inSet setNumber: String) async throws -> [CatalogMinifigure] {
    guard let number = SetDetailsDraft.catalogSetNumber(setNumber) else { throw ServiceError.notFound }
    let figures: [RBSetMinifig] = try await allPages("sets/\(number)/minifigs/", maxPages: 1)
    return figures.map { figure in
      CatalogMinifigure(
        figureNumber: figure.setNum,
        name: figure.setName,
        quantity: figure.quantity,
        imageURL: figure.setImgUrl.flatMap(URL.init(string:))
      )
    }
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    let partNum = try await catalogPartNumber(for: partNumber)
    let colors: [RBPartColor] = try await allPages("parts/\(partNum)/colors/", maxPages: 2)
    let topColors = colors.sorted { $0.numSets > $1.numSets }.prefix(colorsPerPart)
    var seen = Set<String>()
    var found: [CatalogSet] = []
    for color in topColors {
      // A very common piece can be in thousands of sets; a few pages are
      // plenty to rank by, and each page costs a rate-limited request.
      let sets: [RBSet] = try await allPages("parts/\(partNum)/colors/\(color.colorId)/sets/", maxPages: 3)
      for set in sets where seen.insert(set.setNum).inserted {
        found.append(try await catalogSet(set))
      }
    }
    return found
  }

  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage {
    var items = [
      URLQueryItem(name: "page_size", value: String(searchPageSize)),
      URLQueryItem(name: "page", value: String(max(query.page, 1))),
    ]
    if !query.searchText.isEmpty { items.append(URLQueryItem(name: "search", value: query.searchText)) }
    if let theme = query.theme { items.append(URLQueryItem(name: "theme_id", value: String(theme.id))) }
    // Books, gear and other items without pieces aren't sets to build.
    items.append(URLQueryItem(name: "min_parts", value: "1"))
    items.append(URLQueryItem(name: "ordering", value: "-year,set_num"))
    let page: RBPage<RBSet> = try await get("sets/", query: items)
    var sets: [CatalogSet] = []
    for set in page.results {
      sets.append(try await catalogSet(set))
    }
    return CatalogPage(sets: sets, totalCount: page.count ?? sets.count, hasMore: page.next != nil)
  }

  func themes() async throws -> [CatalogTheme] {
    try await loadThemes()
      .filter { $0.parentId == nil }
      .map { CatalogTheme(id: $0.id, name: $0.name) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// Brickognize names parts by their BrickLink number. Rebrickable mostly
  /// uses the same number; where it doesn't, look the BrickLink one up.
  func catalogPartNumber(for partNumber: String) async throws -> String {
    do {
      let part: RBPart = try await get("parts/\(partNumber)/")
      return part.partNum
    } catch ServiceError.notFound {
      let page: RBPage<RBPart> = try await get("parts/", query: [URLQueryItem(name: "bricklink_id", value: partNumber)])
      guard let first = page.results.first else { throw ServiceError.notFound }
      return first.partNum
    }
  }

  // MARK: Helpers

  private func catalogSet(_ set: RBSet) async throws -> CatalogSet {
    CatalogSet(
      setNumber: set.setNum,
      name: set.name,
      theme: try await themeName(set.themeId),
      year: set.year,
      pieceCount: set.numParts.flatMap { $0 > 0 ? $0 : nil },
      imageURL: set.setImgUrl.flatMap(URL.init(string:))
    )
  }

  /// The top-level theme name ("Star Wars" rather than "Episode IV-VI"), to
  /// match how sets are grouped in the app. All themes load in one request.
  private func themeName(_ themeID: Int?) async throws -> String {
    guard let themeID else { return "" }
    if themeNames == nil {
      themeNames = Self.topLevelThemeNames(try await loadThemes())
    }
    return themeNames?[themeID] ?? ""
  }

  private func loadThemes() async throws -> [RBTheme] {
    if let themesTask { return try await themesTask.value }
    let task = Task { () -> [RBTheme] in try await allPages("themes/", maxPages: 3) }
    themesTask = task
    do {
      return try await task.value
    } catch {
      // A failed load is tried again next time.
      themesTask = nil
      throw error
    }
  }

  static func topLevelThemeNames(_ themes: [RBTheme]) -> [Int: String] {
    let byID = Dictionary(themes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var names: [Int: String] = [:]
    for theme in themes {
      var root = theme
      var hops = 0
      while let parentID = root.parentId, let parent = byID[parentID], hops < 10 {
        root = parent
        hops += 1
      }
      names[theme.id] = root.name
    }
    return names
  }

  static func kind(ofPartNamed name: String, printOf: String?) -> CatalogPart.Kind {
    let lowered = name.lowercased()
    if lowered.contains("sticker") { return .sticker }
    if printOf != nil || lowered.contains("print") { return .printed }
    if lowered.hasPrefix("minifig") { return .minifigure }
    return .brick
  }

  /// Reads a list, following Rebrickable's `next` page up to `maxPages`
  /// pages of 1,000, so long lists aren't cut off at the first page.
  private func allPages<Item: Decodable & Sendable>(
    _ path: String,
    maxPages: Int,
    query: [URLQueryItem] = []
  ) async throws -> [Item] {
    let first = query + [URLQueryItem(name: "page_size", value: "1000")]
    var page: RBPage<Item> = try await get(path, query: first)
    var items = page.results
    var number = 1
    while page.next != nil, number < maxPages {
      number += 1
      page = try await get(path, query: first + [URLQueryItem(name: "page", value: String(number))])
      items += page.results
    }
    return items
  }

  private func get<Response: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> Response {
    var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)
    if !query.isEmpty { components?.queryItems = query }
    guard let url = components?.url else { throw ServiceError.notFound }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    request.setValue("key \(apiKey)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    var attempt = 0
    while true {
      do {
        let (data, _) = try await http.send(request)
        do {
          return try decoder.decode(Response.self, from: data)
        } catch {
          throw ServiceError.unreadableResponse
        }
      } catch ServiceError.rateLimited where attempt < 2 {
        attempt += 1
        try await Task.sleep(for: retryDelay)
      } catch ServiceError.unauthorized {
        throw ServiceError.notConfigured(feature: "Rebrickable key")
      }
    }
  }
}

// Rebrickable's JSON, decoded with snake_case keys converted.

nonisolated struct RBPage<Item: Decodable & Sendable>: Decodable, Sendable {
  var results: [Item]
  /// How many items match across every page.
  var count: Int?
  /// The next page's address, when there is one.
  var next: String?
}

nonisolated struct RBSet: Decodable, Sendable {
  var setNum: String
  var name: String
  var year: Int?
  var themeId: Int?
  var numParts: Int?
  var setImgUrl: String?
}

nonisolated struct RBTheme: Decodable, Sendable {
  var id: Int
  var parentId: Int?
  var name: String
}

nonisolated struct RBPart: Decodable, Sendable {
  var partNum: String
  var name: String
  var partImgUrl: String?
  var printOf: String?
}

nonisolated struct RBPartColor: Decodable, Sendable {
  var colorId: Int
  var numSets: Int
}

nonisolated struct RBColor: Decodable, Sendable {
  var name: String
  var rgb: String?
  var isTrans: Bool?
}

/// One minifigure in a set's list. Rebrickable files minifigures like sets,
/// so the figure's number and name come as `set_num` and `set_name`.
nonisolated struct RBSetMinifig: Decodable, Sendable {
  var setNum: String
  var setName: String
  var quantity: Int
  var setImgUrl: String?
}

nonisolated struct RBSetPart: Decodable, Sendable {
  var part: RBPart
  var color: RBColor?
  var quantity: Int
  var isSpare: Bool
}

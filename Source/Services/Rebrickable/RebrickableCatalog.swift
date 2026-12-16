import Foundation

/// Set details, parts lists and "which sets contain this part" from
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
  private var themeNames: [Int: String]?
  private var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
  }

  init(apiKey: String, http: any HTTPClient = URLSession.shared, colorsPerPart: Int = 2, retryDelay: Duration = .seconds(2)) {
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
      } catch ServiceError.badResponse(statusCode: 404) {
        continue
      }
    }
    throw ServiceError.notFound
  }

  func parts(inSet setNumber: String) async throws -> [CatalogPart] {
    let number = setNumber.contains("-") ? setNumber : "\(setNumber)-1"
    let page: RBPage<RBSetPart> = try await get("sets/\(number)/parts/", query: [URLQueryItem(name: "page_size", value: "1000")])
    return page.results.filter { !$0.isSpare }.map { line in
      CatalogPart(
        partNumber: line.part.partNum,
        name: line.part.name,
        color: line.color?.name,
        quantity: line.quantity,
        kind: Self.kind(ofPartNamed: line.part.name, printOf: line.part.printOf),
        imageURL: line.part.partImgUrl.flatMap(URL.init(string:))
      )
    }
  }

  func sets(containingPart partNumber: String) async throws -> [CatalogSet] {
    let partNum = try await rebrickablePartNumber(for: partNumber)
    let colors: RBPage<RBPartColor> = try await get("parts/\(partNum)/colors/", query: [URLQueryItem(name: "page_size", value: "1000")])
    let topColors = colors.results.sorted { $0.numSets > $1.numSets }.prefix(colorsPerPart)
    var seen = Set<String>()
    var found: [CatalogSet] = []
    for color in topColors {
      let page: RBPage<RBSet> = try await get(
        "parts/\(partNum)/colors/\(color.colorId)/sets/",
        query: [URLQueryItem(name: "page_size", value: "1000")]
      )
      for set in page.results where seen.insert(set.setNum).inserted {
        found.append(try await catalogSet(set))
      }
    }
    return found
  }

  // MARK: Helpers

  /// Brickognize names parts by their BrickLink number. Rebrickable mostly
  /// uses the same number; where it doesn't, look the BrickLink one up.
  private func rebrickablePartNumber(for partNumber: String) async throws -> String {
    do {
      let part: RBPart = try await get("parts/\(partNumber)/")
      return part.partNum
    } catch ServiceError.badResponse(statusCode: 404) {
      let page: RBPage<RBPart> = try await get("parts/", query: [URLQueryItem(name: "bricklink_id", value: partNumber)])
      guard let first = page.results.first else { throw ServiceError.notFound }
      return first.partNum
    }
  }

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
      let page: RBPage<RBTheme> = try await get("themes/", query: [URLQueryItem(name: "page_size", value: "1000")])
      themeNames = Self.topLevelThemeNames(page.results)
    }
    return themeNames?[themeID] ?? ""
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
      } catch ServiceError.badResponse(statusCode: 429) where attempt < 2 {
        attempt += 1
        try await Task.sleep(for: retryDelay)
      } catch ServiceError.badResponse(statusCode: 401), ServiceError.badResponse(statusCode: 403) {
        throw ServiceError.notConfigured(feature: "Rebrickable key")
      }
    }
  }
}

// Rebrickable's JSON, decoded with snake_case keys converted.

struct RBPage<Item: Decodable & Sendable>: Decodable, Sendable {
  var results: [Item]
}

struct RBSet: Decodable, Sendable {
  var setNum: String
  var name: String
  var year: Int?
  var themeId: Int?
  var numParts: Int?
  var setImgUrl: String?
}

struct RBTheme: Decodable, Sendable {
  var id: Int
  var parentId: Int?
  var name: String
}

struct RBPart: Decodable, Sendable {
  var partNum: String
  var name: String
  var partImgUrl: String?
  var printOf: String?
}

struct RBPartColor: Decodable, Sendable {
  var colorId: Int
  var numSets: Int
}

struct RBColor: Decodable, Sendable {
  var name: String
}

struct RBSetPart: Decodable, Sendable {
  var part: RBPart
  var color: RBColor?
  var quantity: Int
  var isSpare: Bool
}

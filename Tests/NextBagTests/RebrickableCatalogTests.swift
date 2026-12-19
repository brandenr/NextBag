import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

struct RebrickableCatalogTests {
  private let themes = """
  {"count": 3, "results": [
    {"id": 158, "parent_id": null, "name": "Star Wars"},
    {"id": 171, "parent_id": 158, "name": "Ultimate Collector Series"},
    {"id": 494, "parent_id": null, "name": "Friends"}
  ]}
  """

  private func set(_ number: String, name: String, theme: Int, parts: Int = 100) -> String {
    #"{"set_num": "\#(number)", "name": "\#(name)", "year": 2021, "theme_id": \#(theme), "num_parts": \#(parts), "set_img_url": "https://cdn.example.com/\#(number).jpg"}"#
  }

  @Test func looksUpABoxNumberWithItsVariantAndTopLevelTheme() async throws {
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/75316-1": [.init(status: 200, body: set("75316-1", name: "Mandalorian Starfighter", theme: 171, parts: 544))],
      "/api/v3/lego/themes?page_size=1000": [.init(status: 200, body: themes)],
    ])
    let catalog = RebrickableCatalog(apiKey: "secret", http: http, retryDelay: .zero)

    let found = try await catalog.set(number: "75316")

    #expect(found.setNumber == "75316-1")
    #expect(found.theme == "Star Wars")
    #expect(found.pieceCount == 544)
    let first = try #require(http.requests.first)
    #expect(first.url?.absoluteString == "https://rebrickable.com/api/v3/lego/sets/75316-1/")
    #expect(first.value(forHTTPHeaderField: "Authorization") == "key secret")
  }

  @Test func unknownSetsAreNotFound() async {
    let catalog = RebrickableCatalog(apiKey: "k", http: FakeHTTPClient([:]), retryDelay: .zero)
    await #expect(throws: ServiceError.notFound) { try await catalog.set(number: "99999") }
    await #expect(throws: ServiceError.notFound) { try await catalog.set(number: "a/b") }
  }

  @Test func aRejectedKeyReadsAsMissing() async {
    let http = FakeHTTPClient(["/api/v3/lego/sets/75316-1": [.init(status: 401, body: "{}")]])
    let catalog = RebrickableCatalog(apiKey: "bad", http: http, retryDelay: .zero)
    await #expect(throws: ServiceError.notConfigured(feature: "Rebrickable key")) {
      try await catalog.set(number: "75316")
    }
  }

  @Test func retriesWhenRateLimited() async throws {
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/41165-1": [
        .init(status: 429, body: "{}"),
        .init(status: 200, body: set("41165-1", name: "Anna's Canoe Expedition", theme: 494)),
      ],
      "/api/v3/lego/themes?page_size=1000": [.init(status: 200, body: themes)],
    ])
    let found = try await RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero).set(number: "41165")
    #expect(found.name == "Anna's Canoe Expedition")
    #expect(found.theme == "Friends")
  }

  @Test func findsSetsContainingAPartAcrossItsMainColors() async throws {
    let http = FakeHTTPClient([
      "/api/v3/lego/parts/3001": [.init(status: 404, body: "{}")],
      "/api/v3/lego/parts?bricklink_id=3001": [.init(status: 200, body: #"{"results": [{"part_num": "3001x", "name": "Brick 2 x 4"}]}"#)],
      "/api/v3/lego/parts/3001x/colors?page_size=1000": [.init(status: 200, body: #"{"results": [{"color_id": 1, "num_sets": 5}, {"color_id": 4, "num_sets": 50}, {"color_id": 7, "num_sets": 1}]}"#)],
      "/api/v3/lego/parts/3001x/colors/4/sets?page_size=1000": [.init(status: 200, body: "{\"results\": [\(set("10230-1", name: "Mini Modulars", theme: 158)), \(set("75316-1", name: "Mandalorian Starfighter", theme: 171))]}")],
      "/api/v3/lego/parts/3001x/colors/1/sets?page_size=1000": [.init(status: 200, body: "{\"results\": [\(set("75316-1", name: "Mandalorian Starfighter", theme: 171))]}")],
      "/api/v3/lego/themes?page_size=1000": [.init(status: 200, body: themes)],
    ])
    let sets = try await RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero).sets(containingPart: "3001")

    #expect(sets.map(\.setNumber) == ["10230-1", "75316-1"])
    #expect(!http.requests.contains { $0.url?.absoluteString.contains("/colors/7/") == true })
  }

  @Test func longPartListsFollowTheNextPage() async throws {
    func line(_ part: String) -> String {
      #"{"part": {"part_num": "\#(part)", "name": "Brick \#(part)"}, "color": {"name": "Red"}, "quantity": 1, "is_spare": false}"#
    }
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/10294-1/parts?inc_minifig_parts=1&page_size=1000": [.init(status: 200, body: #"{"next": "https://rebrickable.com/api/v3/lego/sets/10294-1/parts/?page=2&page_size=1000", "results": [\#(line("a"))]}"#)],
      "/api/v3/lego/sets/10294-1/parts?inc_minifig_parts=1&page_size=1000&page=2": [.init(status: 200, body: #"{"next": null, "results": [\#(line("b"))]}"#)],
    ])
    let parts = try await RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero).parts(inSet: "10294")
    #expect(parts.map(\.partNumber) == ["a", "b"])
  }

  @Test func partColorsKeepTheirHexAndTranslucency() async throws {
    let body = #"{"next": null, "results": [{"part": {"part_num": "3001", "name": "Brick 2 x 4"}, "color": {"name": "Trans-Clear", "rgb": "FCFCFC", "is_trans": true}, "quantity": 3, "is_spare": false}]}"#
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/6000-1/parts?inc_minifig_parts=1&page_size=1000": [.init(status: 200, body: body)],
    ])
    let parts = try await RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero).parts(inSet: "6000")
    #expect(parts.first?.colorHex == "FCFCFC")
    #expect(parts.first?.isTransparent == true)
  }

  @Test func aPartInOneColorIsOneLineWithMinifigurePartsIncluded() async throws {
    let body = #"{"next": null, "results": [{"part": {"part_num": "3626c", "name": "Minifig Head"}, "color": {"name": "Yellow"}, "quantity": 1, "is_spare": false}, {"part": {"part_num": "3626c", "name": "Minifig Head"}, "color": {"name": "Yellow"}, "quantity": 2, "is_spare": false}, {"part": {"part_num": "3626c", "name": "Minifig Head"}, "color": {"name": "Tan"}, "quantity": 1, "is_spare": false}]}"#
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/6000-1/parts?inc_minifig_parts=1&page_size=1000": [.init(status: 200, body: body)],
    ])
    let parts = try await RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero).parts(inSet: "6000")
    #expect(parts.map(\.color) == ["Yellow", "Tan"])
    #expect(parts.map(\.quantity) == [3, 1])
  }

  @Test func themesRollUpToTheirTopLevel() {
    let names = RebrickableCatalog.topLevelThemeNames([
      RBTheme(id: 1, parentId: nil, name: "Star Wars"),
      RBTheme(id: 2, parentId: 1, name: "Episode IV-VI"),
      RBTheme(id: 3, parentId: 2, name: "Deep"),
      RBTheme(id: 4, parentId: 99, name: "Orphan"),
    ])
    #expect(names == [1: "Star Wars", 2: "Star Wars", 3: "Star Wars", 4: "Orphan"])
  }

  @Test func partKindsComeFromNames() {
    #expect(RebrickableCatalog.kind(ofPartNamed: "Sticker Sheet for Set 75316-1", printOf: nil) == .sticker)
    #expect(RebrickableCatalog.kind(ofPartNamed: "Tile 1 x 2 with Print", printOf: nil) == .printed)
    #expect(RebrickableCatalog.kind(ofPartNamed: "Tile 1 x 2", printOf: "3069b") == .printed)
    #expect(RebrickableCatalog.kind(ofPartNamed: "Brick 2 x 4", printOf: nil) == .brick)
  }

  // MARK: Catalog search

  private let searchQuery = "page_size=40&page=1&search=falcon&theme_id=158&min_parts=1&ordering=-year,set_num"

  @Test func searchesTheWholeCatalogWithTopLevelThemes() async throws {
    let http = FakeHTTPClient([
      "/api/v3/lego/sets?\(searchQuery)": [.init(status: 200, body: """
      {"count": 41, "next": "https://rebrickable.com/api/v3/lego/sets/?page=2", "results": [\(set("75192-1", name: "Millennium Falcon", theme: 171, parts: 7541))]}
      """)],
      "/api/v3/lego/themes?page_size=1000": [.init(status: 200, body: themes)],
    ])
    let catalog = RebrickableCatalog(apiKey: "secret", http: http, retryDelay: .zero)

    let page = try await catalog.searchSets(CatalogQuery(text: "  falcon ", theme: CatalogTheme(id: 158, name: "Star Wars")))

    #expect(page.totalCount == 41)
    #expect(page.hasMore)
    let found = try #require(page.sets.first)
    #expect(found.setNumber == "75192-1")
    #expect(found.theme == "Star Wars")
    #expect(found.year == 2021)
    #expect(found.pieceCount == 7541)
    #expect(found.imageURL?.absoluteString == "https://cdn.example.com/75192-1.jpg")
    #expect(http.requests.first?.value(forHTTPHeaderField: "Authorization") == "key secret")
  }

  @Test func browsingAThemeSendsNoWordsAndLaterPagesAskForTheirNumber() async throws {
    let http = FakeHTTPClient([
      "/api/v3/lego/sets?page_size=40&page=3&theme_id=494&min_parts=1&ordering=-year,set_num": [.init(status: 200, body: """
      {"count": 81, "next": null, "results": [\(set("41165-1", name: "Anna's Canoe Expedition", theme: 494))]}
      """)],
      "/api/v3/lego/themes?page_size=1000": [.init(status: 200, body: themes)],
    ])
    let catalog = RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero)

    let page = try await catalog.searchSets(CatalogQuery(text: " ", theme: CatalogTheme(id: 494, name: "Friends"), page: 3))

    #expect(page.sets.map(\.name) == ["Anna's Canoe Expedition"])
    #expect(page.sets.first?.theme == "Friends")
    #expect(!page.hasMore)
  }

  @Test func searchWithARejectedKeyReadsAsMissing() async {
    let http = FakeHTTPClient(["/api/v3/lego/sets?\(searchQuery)": [.init(status: 403, body: "{}")]])
    let catalog = RebrickableCatalog(apiKey: "bad", http: http, retryDelay: .zero)
    await #expect(throws: ServiceError.notConfigured(feature: "Rebrickable key")) {
      try await catalog.searchSets(CatalogQuery(text: "falcon", theme: CatalogTheme(id: 158, name: "Star Wars")))
    }
  }

  @Test func themeListIsTopLevelOnlyInNameOrderAndLoadsOnce() async throws {
    let http = FakeHTTPClient([
      "/api/v3/lego/sets/75316-1": [.init(status: 200, body: set("75316-1", name: "Mandalorian Starfighter", theme: 171))],
      "/api/v3/lego/themes?page_size=1000": [.init(status: 200, body: themes)],
    ])
    let catalog = RebrickableCatalog(apiKey: "k", http: http, retryDelay: .zero)

    _ = try await catalog.set(number: "75316")
    let themeList = try await catalog.themes()

    #expect(themeList == [CatalogTheme(id: 494, name: "Friends"), CatalogTheme(id: 158, name: "Star Wars")])
    #expect(http.requests.filter { $0.url?.path().contains("/themes") == true }.count == 1)
  }

  @Test func anUnconfiguredCatalogCantSearch() async {
    let unconfigured = AppServices.unconfigured.catalog
    await #expect(throws: ServiceError.notConfigured(feature: "Set catalog")) {
      try await unconfigured.searchSets(CatalogQuery(text: "falcon"))
    }
    await #expect(throws: ServiceError.notConfigured(feature: "Set catalog")) {
      try await unconfigured.themes()
    }
  }

  @Test func aQueryIsEmptyWithoutWordsOrATheme() {
    #expect(CatalogQuery(text: "  ").isEmpty)
    #expect(!CatalogQuery(text: "21335").isEmpty)
    #expect(!CatalogQuery(theme: CatalogTheme(id: 1, name: "Technic")).isEmpty)
  }
}
